import { prisma } from "../../lib/prisma.ts";
import { AppError } from "../../utils/AppError.ts";
import type { PutEvaluationConfigInput } from "./evaluationConfig.validators.ts";

/**
 * Returns the retailer's evaluation config, or 404 if never set. Callers who need
 * the effective weights when none exist should apply the CLAUDE.md defaults
 * (0.40/0.35/0.25) — the scoring service does exactly that.
 */
export async function getEvaluationConfig(retailerId: string) {
  const config = await prisma.vendorEvaluationConfig.findUnique({
    where: { retailer_id: retailerId },
  });
  if (!config) {
    throw new AppError("Vendor evaluation config not found", 404);
  }
  return config;
}

/** Creates or updates the single per-retailer config (retailer_id is unique). */
export async function upsertEvaluationConfig(
  retailerId: string,
  input: PutEvaluationConfigInput,
) {
  return prisma.vendorEvaluationConfig.upsert({
    where: { retailer_id: retailerId },
    create: {
      retailer_id: retailerId,
      cost_weight: input.cost_weight,
      quality_weight: input.quality_weight,
      delivery_weight: input.delivery_weight,
    },
    update: {
      cost_weight: input.cost_weight,
      quality_weight: input.quality_weight,
      delivery_weight: input.delivery_weight,
    },
  });
}
