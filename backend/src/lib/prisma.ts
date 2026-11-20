import { PrismaMariaDb } from "@prisma/adapter-mariadb";
import { PrismaClient } from "../../generated/prisma/client.ts";
import { env } from "../config/env.ts";

/**
 * MySQL 8 authenticates with `caching_sha2_password`. After the MySQL server
 * restarts (e.g. a PC reboot) its password cache is empty, and the first login
 * over a plain (non-TLS) local connection needs the server's RSA public key.
 * Without `allowPublicKeyRetrieval` the mariadb driver refuses
 * (ER_CANNOT_RETRIEVE_RSA_KEY), every query hits a 10s pool timeout, and the app
 * reports "cannot reach the server". Fine for this local MySQL; an explicit
 * value already present in DATABASE_URL wins.
 */
function withPublicKeyRetrieval(raw: string): string {
  try {
    const url = new URL(raw);
    if (!url.searchParams.has("allowPublicKeyRetrieval")) {
      url.searchParams.set("allowPublicKeyRetrieval", "true");
    }
    return url.toString();
  } catch {
    return raw; // let the adapter report a malformed URL as before
  }
}

const adapter = new PrismaMariaDb(withPublicKeyRetrieval(env.DATABASE_URL));

export const prisma = new PrismaClient({ adapter });
