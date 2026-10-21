import { env } from "../../config/env.ts";
import { AppError } from "../../utils/AppError.ts";

/**
 * Module 9 — HTTP client for the ai-service forecasting endpoints. Mirrors
 * bundle.aiClient: any non-2xx / network failure becomes AppError(502) so the
 * service layer surfaces a clean error. Node owns the DB/tenant scoping and sends
 * only anonymised sale records; the ai-service does the ARIMA math and (for
 * interpret) the Gemini phrasing.
 */

export interface SaleRecord {
  date: string; // YYYY-MM-DD
  quantity: number;
}

export interface ForecastDemandInput {
  retailer_id: string;
  product_id: string;
  sales: SaleRecord[];
  granularity?: "weekly" | "daily";
  horizon?: number;
  min_records?: number;
}

export interface ForecastPoint {
  period: string;
  predicted_demand: number;
}

export interface ForecastModelInfo {
  type: string; // "ARIMA" | "MEAN_FALLBACK"
  order: number[] | null;
  aic: number | null;
  method: string;
  window?: number;
}

export interface ForecastDemandResult {
  sufficient_data: boolean;
  data_points_used: number;
  granularity: string;
  horizon: number;
  reason?: string;
  series_length?: number;
  model?: ForecastModelInfo;
  forecast: ForecastPoint[];
  history?: { period: string; units: number }[];
  total_forecast?: number;
}

export interface InterpretForecastInput {
  product_name: string;
  category?: string;
  granularity?: string;
  horizon?: number;
  forecast: ForecastPoint[];
  current_stock: number;
  suggested_quantity: number;
  suggested_timing: string;
  lead_time_days: number | null;
  vendor_name: string | null;
  additional_instructions?: string;
}

export interface InterpretForecastResult {
  justification: string;
  model: string;
}

async function postJson<T>(path: string, body: unknown): Promise<T> {
  let res: Response;
  try {
    res = await fetch(`${env.AI_SERVICE_URL}${path}`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(body),
    });
  } catch (err) {
    throw new AppError(
      `AI service unreachable at ${env.AI_SERVICE_URL}${path}: ${(err as Error).message}`,
      502,
    );
  }
  if (!res.ok) {
    const text = await res.text().catch(() => "");
    throw new AppError(
      `AI service ${path} returned ${res.status}: ${text.slice(0, 200)}`,
      502,
    );
  }
  return (await res.json()) as T;
}

export function forecastDemand(
  input: ForecastDemandInput,
): Promise<ForecastDemandResult> {
  return postJson<ForecastDemandResult>("/forecast-demand", input);
}

export function interpretForecast(
  input: InterpretForecastInput,
): Promise<InterpretForecastResult> {
  return postJson<InterpretForecastResult>("/interpret-forecast", input);
}
