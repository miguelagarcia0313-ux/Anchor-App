import {getApps, initializeApp} from "firebase-admin/app";
import {getFirestore, Timestamp} from "firebase-admin/firestore";
import {AzureOpenAI} from "openai";
import {onCall, HttpsError} from "firebase-functions/https";
import {defineSecret} from "firebase-functions/params";
import * as logger from "firebase-functions/logger";
import {requireUid} from "./callable_auth.js";

if (getApps().length === 0) initializeApp();

const AZURE_OPENAI_ENDPOINT = defineSecret("AZURE_OPENAI_ENDPOINT");
const AZURE_OPENAI_API_KEY = defineSecret("AZURE_OPENAI_API_KEY");
const AZURE_OPENAI_DEPLOYMENT = defineSecret("AZURE_OPENAI_DEPLOYMENT");
const AZURE_OPENAI_API_VERSION = defineSecret("AZURE_OPENAI_API_VERSION");
const secrets = [
  AZURE_OPENAI_ENDPOINT,
  AZURE_OPENAI_API_KEY,
  AZURE_OPENAI_DEPLOYMENT,
  AZURE_OPENAI_API_VERSION,
];

const categories = [
  "groceries",
  "eating_out",
  "subscriptions",
  "entertainment",
  "miscellaneous",
] as const;

type FinanceCategory = (typeof categories)[number];

const defaultBudgets: Record<FinanceCategory, number> = {
  groceries: 150,
  eating_out: 100,
  subscriptions: 30,
  entertainment: 50,
  miscellaneous: 50,
};

const adviceCooldownMs = 60_000;

/**
 * @param {Date} date date to format
 * @return {string} a Firestore-compatible YYYY-MM-DD value
 */
function dateKey(date: Date): string {
  return date.toISOString().slice(0, 10);
}

/**
 * @param {unknown} value untrusted Firestore category
 * @return {boolean} whether the category is supported
 */
function isFinanceCategory(value: unknown): value is FinanceCategory {
  return typeof value === "string" &&
    (categories as readonly string[]).includes(value);
}

/**
 * @param {number} amount amount to round
 * @return {number} currency rounded to cents
 */
function roundMoney(amount: number): number {
  return Math.round(amount * 100) / 100;
}

/**
 * @param {string} uid authenticated user's UID
 * @return {Promise<void>} resolves after reserving the request
 */
async function reserveAdviceRequest(uid: string): Promise<void> {
  const db = getFirestore();
  const ref = db.doc(`users/${uid}/settings/aiAdvice`);
  const now = Date.now();

  await db.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(ref);
    const lastRequestedAt = snapshot.get("lastRequestedAt");
    if (lastRequestedAt instanceof Timestamp &&
        now - lastRequestedAt.toMillis() < adviceCooldownMs) {
      throw new HttpsError(
        "resource-exhausted",
        "Please wait a minute before requesting more advice.",
      );
    }

    transaction.set(ref, {lastRequestedAt: Timestamp.fromMillis(now)});
  });
}

export const getFinanceAdvice = onCall(
  {secrets, maxInstances: 3, timeoutSeconds: 60},
  async (request) => {
    const uid = requireUid(request);
    await reserveAdviceRequest(uid);

    const db = getFirestore();
    const now = new Date();
    const today = dateKey(now);
    const cutoff = dateKey(new Date(now.getTime() - 89 * 24 * 60 * 60 * 1000));
    const monthStart = `${today.slice(0, 7)}-01`;
    const expenses = await db.collection(`users/${uid}/expenses`)
      .where("date", ">=", cutoff)
      .where("date", "<=", today)
      .orderBy("date", "desc")
      .limit(500)
      .get();
    const settings = await db.doc(`users/${uid}/settings/finance`).get();

    const last90DaysSpend: Record<FinanceCategory, number> = {
      groceries: 0,
      eating_out: 0,
      subscriptions: 0,
      entertainment: 0,
      miscellaneous: 0,
    };
    const monthToDateSpend: Record<FinanceCategory, number> = {
      groceries: 0,
      eating_out: 0,
      subscriptions: 0,
      entertainment: 0,
      miscellaneous: 0,
    };
    let includedTransactions = 0;

    for (const expense of expenses.docs) {
      const data = expense.data();
      const amount = data.amount;
      const date = data.date;
      const category = isFinanceCategory(data.userCategory) ?
        data.userCategory : data.autoCategory;
      if (data.pending === true ||
          typeof amount !== "number" ||
          !Number.isFinite(amount) ||
          amount <= 0 ||
          typeof date !== "string" ||
          !isFinanceCategory(category)) {
        continue;
      }

      includedTransactions++;
      last90DaysSpend[category] += amount;
      if (date >= monthStart) monthToDateSpend[category] += amount;
    }

    const budgets = {...defaultBudgets};
    const savedBudgets = settings.get("budgets");
    if (savedBudgets && typeof savedBudgets === "object") {
      for (const category of categories) {
        const value = savedBudgets[category];
        if (typeof value === "number" &&
            Number.isFinite(value) &&
            value > 0) {
          budgets[category] = value;
        }
      }
    }

    const summary = {
      period: "last 90 days",
      monthToDate: today.slice(0, 7),
      transactionCount: includedTransactions,
      spendingLast90DaysByCategory: Object.fromEntries(
        categories.map((category) =>
          [category, roundMoney(last90DaysSpend[category])]),
      ),
      monthToDateSpendingByCategory: Object.fromEntries(
        categories.map((category) =>
          [category, roundMoney(monthToDateSpend[category])]),
      ),
      monthlyBudgets: budgets,
    };

    const deployment = AZURE_OPENAI_DEPLOYMENT.value();
    const client = new AzureOpenAI({
      endpoint: AZURE_OPENAI_ENDPOINT.value(),
      apiKey: AZURE_OPENAI_API_KEY.value(),
      apiVersion: AZURE_OPENAI_API_VERSION.value(),
      deployment,
      timeout: 35_000,
      maxRetries: 1,
    });

    let response;
    try {
      response = await client.chat.completions.create({
        model: deployment,
        messages: [
          {
            role: "system",
            content: "You give cautious, practical budgeting suggestions. " +
              "Use only the supplied aggregated numbers; do not infer " +
              "causes or invent facts. Give 2 to 4 short plain-text " +
              "suggestions. Do not provide investment, tax, or legal advice. " +
              "If there is little or no data, say so plainly.",
          },
          {role: "user", content: JSON.stringify(summary)},
        ],
        max_tokens: 250,
        temperature: 0.3,
      });
    } catch (error) {
      const failure: {
        uid: string;
        errorType: string;
        status?: number;
        code?: string;
        type?: string;
      } = {
        uid,
        errorType: error instanceof Error ? error.name : "UnknownError",
      };
      if (error instanceof Error) {
        const apiError = error as Error & {
          status?: unknown;
          code?: unknown;
          type?: unknown;
        };
        if (typeof apiError.status === "number") {
          failure.status = apiError.status;
        }
        if (typeof apiError.code === "string") {
          failure.code = apiError.code;
        }
        if (typeof apiError.type === "string") {
          failure.type = apiError.type;
        }
      }
      logger.error("Azure finance advice request failed", failure);
      throw new HttpsError(
        "unavailable",
        "AI advice is unavailable. Check the Azure deployment and quota.",
      );
    }

    const choice = response.choices[0];
    const content = choice?.message.content;
    const advice = typeof content === "string" ? content.trim() : "";
    if (!advice) {
      logger.error("Azure finance advice response contained no text", {
        uid,
        choiceCount: response.choices.length,
        finishReason: choice?.finish_reason ?? "no-choice",
        contentType: content === null ? "null" : typeof content,
      });
      throw new HttpsError(
        "internal",
        "The AI service returned no advice. Please try again.",
      );
    }

    return {advice};
  },
);
