/**
 * Test/seed helper: inserts a Product directly for a retailer.
 * Needed because the Product API (Module 4) isn't built yet, but vendor-product
 * linking (Module 3) needs real products to reference.
 *
 * Prints ONLY the new product_id to stdout so scripts can capture it.
 *
 * Usage:
 *   npx tsx scripts/create-product.ts --retailer-id <id> --name "Rice 5kg" --sku RICE-5KG-001 --price 1200
 */
import { prisma } from "../src/lib/prisma.ts";

function parseArgs(argv: string[]): Record<string, string> {
  const out: Record<string, string> = {};
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg?.startsWith("--")) {
      const key = arg.slice(2);
      const value = argv[i + 1];
      if (value === undefined || value.startsWith("--")) {
        throw new Error(`Missing value for --${key}`);
      }
      out[key] = value;
      i++;
    }
  }
  return out;
}

async function main() {
  const args = parseArgs(process.argv.slice(2));
  const retailerId = args["retailer-id"];
  if (!retailerId || !args.name || !args.sku || !args.price) {
    console.error(
      'Usage: npx tsx scripts/create-product.ts --retailer-id <id> --name <name> --sku <sku> --price <price>',
    );
    process.exit(1);
  }

  const product = await prisma.product.create({
    data: {
      retailer_id: retailerId,
      product_name: args.name,
      category: args.category ?? "General",
      description: args.description ?? "Seed product for Module 3 tests",
      sku: args.sku,
      price: Number(args.price),
      stock_quantity: Number(args.stock ?? 100),
      low_stock_threshold: Number(args.threshold ?? 10),
    },
  });

  process.stdout.write(product.product_id);
  process.exit(0);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
