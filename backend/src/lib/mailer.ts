import { env } from "../config/env.ts";
import { AppError } from "../utils/AppError.ts";

const SENDGRID_URL = "https://api.sendgrid.com/v3/mail/send";

interface EmailMessage {
  to: string;
  subject: string;
  text: string;
}

async function sendViaSendGrid(message: EmailMessage): Promise<void> {
  if (!env.SENDGRID_API_KEY || !env.SENDGRID_FROM_EMAIL) {
    console.error(
      "[mailer:sendgrid] NOT CONFIGURED — " +
        `SENDGRID_API_KEY present=${Boolean(env.SENDGRID_API_KEY)}, ` +
        `SENDGRID_FROM_EMAIL="${env.SENDGRID_FROM_EMAIL}"`,
    );
    throw new AppError(
      "Email service is not configured (missing SENDGRID_API_KEY or SENDGRID_FROM_EMAIL)",
      500,
    );
  }

  console.info(
    `[mailer:sendgrid] POST ${SENDGRID_URL} — from="${env.SENDGRID_FROM_EMAIL}" ` +
      `to="${message.to}" apiKeyPrefix="${env.SENDGRID_API_KEY.slice(0, 7)}…"`,
  );

  let res: Response;
  try {
    res = await fetch(SENDGRID_URL, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${env.SENDGRID_API_KEY}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        personalizations: [{ to: [{ email: message.to }] }],
        from: { email: env.SENDGRID_FROM_EMAIL },
        subject: message.subject,
        content: [{ type: "text/plain", value: message.text }],
      }),
    });
  } catch (err) {
    // Network-level failure — request never reached SendGrid (DNS, TLS, offline).
    console.error("[mailer:sendgrid] fetch threw (request not sent):", err);
    throw new AppError("Failed to send email", 502);
  }

  const body = await res.text().catch(() => "");
  const messageId = res.headers.get("x-message-id") ?? "(none)";
  console.info(
    `[mailer:sendgrid] response status=${res.status} ${res.statusText} ` +
      `x-message-id=${messageId} body=${body ? JSON.stringify(body) : "(empty)"}`,
  );

  if (!res.ok) {
    console.error(
      `[mailer:sendgrid] SEND FAILED status=${res.status} body=${body}`,
    );
    throw new AppError("Failed to send email", 502);
  }

  console.info(
    `[mailer:sendgrid] accepted by SendGrid (status ${res.status}) for ${message.to}`,
  );
}

function sendViaConsole(message: EmailMessage): void {
  console.info(
    `[mailer:console] To: ${message.to} | Subject: ${message.subject}\n${message.text}`,
  );
}

async function sendEmail(message: EmailMessage): Promise<void> {
  if (env.EMAIL_TRANSPORT === "console") {
    sendViaConsole(message);
    return;
  }
  await sendViaSendGrid(message);
}

export async function sendPasswordResetOtp(
  to: string,
  otp: string,
): Promise<void> {
  await sendEmail({
    to,
    subject: "Your Tijara password reset code",
    text:
      `Your Tijara password reset code is ${otp}.\n\n` +
      `It expires in ${env.OTP_EXPIRY_MINUTES} minutes. ` +
      `If you did not request this, you can safely ignore this email.`,
  });
}
