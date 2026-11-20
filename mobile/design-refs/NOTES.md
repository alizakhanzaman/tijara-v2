# Design references: what we borrow

Four reference boards in this folder. My read of each, then what Tijara takes from it. Your summary was right on all four; additions are marked **+**.

## ref-plants (plant care app)
**Why it works:** the domain shows on every screen. Leaf photography fills the first screen, a wave of leaves curves into the login form, and a small leaf sprig sits next to "Welcome Back" / "Register". The form is calm: pale green tinted pill inputs with a leading icon, an eye toggle, an inline green tick on a valid field, and one big rounded primary button. The first screen is a headline plus a frosted "Sign in" pill and a plain "Create an account" link.
**+** The back button is a soft round chip, not a bare arrow, so it reads as touchable without a heavy app bar.
**+** Generous white space: only ~5 elements per screen.

**We take:** the hero image curving into the form (our version: an awning-scallop edge), the sprig beside headings (our line-art accent), tinted pill inputs with leading icons, eye toggle, valid-field tick, the round back chip, and the "big pill + quiet text link" first screen.
**We skip:** the Facebook/Google/Apple row (Tijara has no social sign-in, so no fake buttons) and the photography itself (we use vector line art: no stock photos, and it stays crisp and small).

## ref-matcha (MOYA)
**Why it works:** total commitment to two colours (deep olive + warm cream) on every surface, so even a checkout screen feels on-brand. Texture does the rest: a paper grain on the cream and faint leaf line-art on the splash and catalogue header. The wordmark is a wide-tracked high-contrast serif, used for brand moments only, with everything else in a plain sans. Small-caps tracked labels ("EXPLORE OUR COLLECTION … VIEW ALL") give sections structure without heavy headers. Circular category tiles, product cards with a soft square image well, a round dark "+" on each card, one dark full-width CTA ("PLACE ORDER"), and a dark bottom bar that grounds the screen.
**+** The splash's thin loading bar and two-line tagline ("PREMIUM MATCHA. / MINDFUL MOMENTS.") make even a wait feel designed.
**+** The greeting ("Good morning, Emma. What brings you calm today?") gives the home screen a voice.

**We take:** almost everything structural. Two-colour commitment (bottle green + bone, vermillion as a rare spark), a serif display face for brand moments only, small-caps section labels with VIEW ALL, circular quick-action tiles, image-well product cards with a round "+", a dark green bottom bar, a splash with tagline + thin progress bar, a voiced greeting, and line-art as a faint texture.

## ref-icecream
**Why it works:** a coloured hero panel with one curved/cut edge, floating decorative circles that add depth for free, and rounded-square category tiles where the selected one is filled.
**We take:** the curved hero panel edge (the awning scallop again), a couple of soft floating circles in hero areas, and filled-when-selected tiles (matches our existing `SelectPill` behaviour).
**We skip:** the purple palette and the script display font.

## ref-coffee
Mostly AI-generated noise (garbled text, inconsistent layouts).
**We take:** only the warm monochrome mood and the soft, generously rounded cream cards. Nothing structural.

## The lesson
The identity comes from **domain motifs + typography + texture + imagery**, not colour. Last pass changed colour only, which is why it read as "Material with new paint". This pass adds:

| Lever | Tijara's version |
|---|---|
| Domain motif | Tarazu (balance scale, fair trade), jaali (Mughal eight-point lattice), shop awning scallop, khata ledger |
| Typography | Fraunces serif for brand moments + big numbers; Inter for everything people read; small-caps tracked labels |
| Texture | Jaali at 4–8% on green heroes; faint paper grain on bone |
| Imagery | Single-stroke line art (shopfront, bag, parcel, AI chat sparkle, rising chart, crate): green on bone, vermillion only for tiny sparks |
| Structure | Awning-edged heroes, circular quick actions, image-well cards with a round "+", dark green bottom bar, round back chip on bone detail bars |
