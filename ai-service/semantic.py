"""
Tier-2 semantic product matching (Module 5 Phase C).

Per-retailer FAISS index of the product catalog, persisted to disk, queried with
a multilingual sentence embedding of the customer's product mention. Node owns
tier-1 (keyword) matching and the database; this module is pure ML + files.

Heavy imports (sentence_transformers, faiss) are done lazily inside functions so
the FastAPI app and /health start instantly and don't pay the model-load cost
until the first embedding is actually needed.
"""

import json
import os
import threading

DEFAULT_MODEL = "paraphrase-multilingual-MiniLM-L12-v2"

_model = None
_model_lock = threading.Lock()


def _get_model():
    """Load (once) the multilingual embedding model. First call downloads it."""
    global _model
    if _model is None:
        with _model_lock:
            if _model is None:
                from sentence_transformers import SentenceTransformer

                _model = SentenceTransformer(os.getenv("EMBED_MODEL", DEFAULT_MODEL))
    return _model


def _index_dir() -> str:
    d = os.getenv(
        "FAISS_INDEX_DIR", os.path.join(os.path.dirname(__file__), "data", "faiss")
    )
    os.makedirs(d, exist_ok=True)
    return d


def _paths(retailer_id: str) -> tuple[str, str]:
    # retailer_id is a server-issued UUID, safe as a filename. The .ids.json
    # sidecar maps FAISS row order -> product_id (uuids can't be FAISS int ids).
    base = os.path.join(_index_dir(), retailer_id)
    return base + ".faiss", base + ".ids.json"


def _embed(texts: list[str]):
    import numpy as np

    vecs = _get_model().encode(
        texts, normalize_embeddings=True, convert_to_numpy=True
    )
    return np.asarray(vecs, dtype="float32")


def rebuild_index(retailer_id: str, products: list[dict]) -> dict:
    """
    (Re)build a retailer's FAISS index from its catalog corpus.
    `products` = [{"product_id": str, "text": str}]. Empty corpus removes the
    index files. Uses inner product on L2-normalized vectors == cosine similarity.
    """
    import faiss

    idx_path, ids_path = _paths(retailer_id)

    if not products:
        for p in (idx_path, ids_path):
            if os.path.exists(p):
                os.remove(p)
        return {"index_file_path": idx_path, "product_count": 0}

    ids = [p["product_id"] for p in products]
    vecs = _embed([p["text"] for p in products])
    index = faiss.IndexFlatIP(vecs.shape[1])
    index.add(vecs)
    faiss.write_index(index, idx_path)
    with open(ids_path, "w", encoding="utf-8") as f:
        json.dump(ids, f)
    return {"index_file_path": idx_path, "product_count": len(ids)}


def match(retailer_id: str, query: str, top_n: int = 5) -> dict:
    """
    Return the top-N catalog products closest to `query` as
    [{"product_id", "score"}], score = cosine similarity in [-1, 1].
    `exists: False` when the retailer has no index yet (Node then rebuilds).
    """
    import faiss

    idx_path, ids_path = _paths(retailer_id)
    if not (os.path.exists(idx_path) and os.path.exists(ids_path)):
        return {"exists": False, "matches": []}

    index = faiss.read_index(idx_path)
    with open(ids_path, encoding="utf-8") as f:
        ids = json.load(f)

    scores, idxs = index.search(_embed([query]), min(top_n, len(ids)))
    matches = [
        {"product_id": ids[i], "score": float(s)}
        for s, i in zip(scores[0], idxs[0])
        if i >= 0
    ]
    return {"exists": True, "matches": matches}
