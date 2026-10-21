import { asyncHandler } from "../../utils/asyncHandler.ts";
import { getRetailerId } from "../../utils/tenant.ts";
import * as configService from "./evaluationConfig.service.ts";
import { putEvaluationConfigSchema } from "./evaluationConfig.validators.ts";

export const getEvaluationConfig = asyncHandler(async (req, res) => {
  const config = await configService.getEvaluationConfig(getRetailerId(req));
  res.status(200).json({ config });
});

export const putEvaluationConfig = asyncHandler(async (req, res) => {
  const input = putEvaluationConfigSchema.parse(req.body);
  const config = await configService.upsertEvaluationConfig(
    getRetailerId(req),
    input,
  );
  res.status(200).json({ config });
});
