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

const dayMs = 24 * 60 * 60 * 1000;
const adviceCooldownMs = 60_000;

type AdviceModule = "tasks" | "health" | "fitness" | "nutrition";
type SummaryLoader = (uid: string) => Promise<Record<string, unknown>>;

/**
 * @param {string} uid authenticated user's UID
 * @param {AdviceModule} module advice module
 * @return {Promise<void>} resolves after reserving the request
 */
async function reserveAdviceRequest(
  uid: string,
  module: AdviceModule,
): Promise<void> {
  const db = getFirestore();
  const ref = db.doc(`users/${uid}/settings/aiAdvice_${module}`);
  const now = Date.now();

  await db.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(ref);
    const lastRequestedAt = snapshot.get("lastRequestedAt");
    if (lastRequestedAt instanceof Timestamp &&
        now - lastRequestedAt.toMillis() < adviceCooldownMs) {
      throw new HttpsError(
        "resource-exhausted",
        "Please wait a minute before requesting more advice in this module.",
      );
    }

    transaction.set(ref, {lastRequestedAt: Timestamp.fromMillis(now)});
  });
}

/**
 * @param {string} uid authenticated user
 * @param {AdviceModule} module module collection owner
 * @param {string} collection module collection
 * @return {FirebaseFirestore.CollectionReference} module records
 */
function moduleRecords(uid: string, module: AdviceModule, collection: string) {
  return getFirestore()
    .collection("users")
    .doc(uid)
    .collection("modules")
    .doc(module)
    .collection(collection);
}

/**
 * @param {string} uid authenticated user
 * @param {AdviceModule} module module settings owner
 * @param {string} document settings document
 * @return {FirebaseFirestore.DocumentReference} module settings
 */
function moduleSettings(uid: string, module: AdviceModule, document: string) {
  return getFirestore()
    .collection("users")
    .doc(uid)
    .collection("modules")
    .doc(module)
    .collection("settings")
    .doc(document);
}

/**
 * @param {unknown} value untrusted numeric value
 * @return {number | null} valid finite number
 */
function finiteNumber(value: unknown): number | null {
  return typeof value === "number" && Number.isFinite(value) ? value : null;
}

/**
 * @param {number} value amount to round
 * @return {number} value rounded to two decimal places
 */
function round(value: number): number {
  return Math.round(value * 100) / 100;
}

/**
 * @param {unknown} value untrusted date value
 * @return {string | null} valid ISO date
 */
function isoDate(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const parsed = Date.parse(value);
  return Number.isNaN(parsed) ? null : new Date(parsed).toISOString();
}

/**
 * @param {string} uid authenticated user
 * @return {Promise<Record<string, unknown>>} task prioritization summary
 */
async function loadTaskSummary(
  uid: string,
): Promise<Record<string, unknown>> {
  const [entrySnapshot, labelSnapshot] = await Promise.all([
    moduleRecords(uid, "tasks", "entries").limit(150).get(),
    moduleRecords(uid, "tasks", "labels").limit(100).get(),
  ]);
  const labels = new Map<string, string>();
  for (const document of labelSnapshot.docs) {
    const name = document.get("name");
    if (typeof name === "string") labels.set(document.id, name.slice(0, 60));
  }

  const tasks = entrySnapshot.docs
    .map((document) => document.data())
    .filter((task) =>
      task.isComplete !== true &&
      task.isReminder !== true &&
      typeof task.medicationId !== "string" &&
      typeof task.title === "string" &&
      task.title.trim().length > 0
    )
    .map((task) => {
      const dueAt = isoDate(task.dueAt);
      return {
        title: (task.title as string).trim().slice(0, 160),
        dueAt,
        label: typeof task.labelId === "string" ?
          labels.get(task.labelId) ?? null : null,
      };
    })
    .sort((first, second) => {
      if (first.dueAt === null) return second.dueAt === null ? 0 : 1;
      if (second.dueAt === null) return -1;
      return first.dueAt.localeCompare(second.dueAt);
    })
    .slice(0, 40);

  return {
    asOf: new Date().toISOString().slice(0, 10),
    activeTasksConsidered: tasks.length,
    tasks,
  };
}

/**
 * @param {string} uid authenticated user
 * @return {Promise<Record<string, unknown>>} hydration habits summary
 */
async function loadHealthSummary(
  uid: string,
): Promise<Record<string, unknown>> {
  const today = new Date().toISOString().slice(0, 10);
  const firstDay = new Date(Date.now() - 6 * dayMs)
    .toISOString()
    .slice(0, 10);
  const [days, profile] = await Promise.all([
    moduleRecords(uid, "health", "days")
      .where("date", ">=", firstDay)
      .where("date", "<=", today)
      .orderBy("date", "asc")
      .limit(7)
      .get(),
    moduleSettings(uid, "health", "profile").get(),
  ]);
  const waterLogs = days.docs.flatMap((document) => {
    const data = document.data();
    const date = typeof data.date === "string" ? data.date : document.id;
    const ounces = finiteNumber(data.ounces);
    return ounces === null ? [] : [{date, ounces: round(ounces)}];
  });
  const loggedOunces = waterLogs.reduce((sum, day) => sum + day.ounces, 0);
  const waterGoalOz = finiteNumber(profile.get("waterGoalOz"));

  return {
    period: "last seven days",
    waterGoalOz: waterGoalOz !== null && waterGoalOz > 0 ? waterGoalOz : null,
    daysWithWaterLogs: waterLogs.length,
    averageOuncesOnLoggedDays: waterLogs.length > 0 ?
      round(loggedOunces / waterLogs.length) : null,
    dailyWaterLogs: waterLogs,
  };
}

/**
 * @param {string} uid authenticated user
 * @return {Promise<Record<string, unknown>>} workout routine summary
 */
async function loadFitnessSummary(
  uid: string,
): Promise<Record<string, unknown>> {
  const workouts = await moduleRecords(uid, "fitness", "workouts")
    .limit(60)
    .get();
  const routines = workouts.docs.flatMap((document) => {
    const workout = document.data();
    if (typeof workout.name !== "string" ||
        typeof workout.category !== "string") {
      return [];
    }
    return [{
      name: workout.name.slice(0, 100),
      category: workout.category.slice(0, 60),
      sets: finiteNumber(workout.sets),
      reps: finiteNumber(workout.reps),
    }];
  });

  return {savedRoutineCount: routines.length, routines};
}

/**
 * @param {string} uid authenticated user
 * @return {Promise<Record<string, unknown>>} nutrition summary
 */
async function loadNutritionSummary(
  uid: string,
): Promise<Record<string, unknown>> {
  const since = Date.now() - 6 * dayMs;
  const [meals, profile] = await Promise.all([
    moduleRecords(uid, "nutrition", "meals")
      .orderBy("loggedAt", "desc")
      .limit(300)
      .get(),
    moduleSettings(uid, "nutrition", "profile").get(),
  ]);
  const dailyTotals = new Map<string, {
    calories: number;
    proteinGrams: number;
    carbsGrams: number;
    sugarGrams: number;
    mealCount: number;
  }>();

  for (const document of meals.docs) {
    const meal = document.data();
    const loggedAt = typeof meal.loggedAt === "string" ?
      Date.parse(meal.loggedAt) : Number.NaN;
    if (Number.isNaN(loggedAt) || loggedAt < since || loggedAt > Date.now()) {
      continue;
    }
    const date = new Date(loggedAt).toISOString().slice(0, 10);
    const totals = dailyTotals.get(date) ?? {
      calories: 0,
      proteinGrams: 0,
      carbsGrams: 0,
      sugarGrams: 0,
      mealCount: 0,
    };
    totals.calories += finiteNumber(meal.calories) ?? 0;
    totals.proteinGrams += finiteNumber(meal.proteinGrams) ?? 0;
    totals.carbsGrams += finiteNumber(meal.carbsGrams) ?? 0;
    totals.sugarGrams += finiteNumber(meal.sugarGrams) ?? 0;
    totals.mealCount++;
    dailyTotals.set(date, totals);
  }

  const days = [...dailyTotals.entries()]
    .sort(([first], [second]) => first.localeCompare(second))
    .map(([date, totals]) => ({
      date,
      calories: round(totals.calories),
      proteinGrams: round(totals.proteinGrams),
      carbsGrams: round(totals.carbsGrams),
      sugarGrams: round(totals.sugarGrams),
      mealCount: totals.mealCount,
    }));
  const totals = days.reduce(
    (sum, day) => ({
      calories: sum.calories + day.calories,
      proteinGrams: sum.proteinGrams + day.proteinGrams,
      carbsGrams: sum.carbsGrams + day.carbsGrams,
      sugarGrams: sum.sugarGrams + day.sugarGrams,
    }),
    {calories: 0, proteinGrams: 0, carbsGrams: 0, sugarGrams: 0},
  );
  const goalData = profile.data() ?? {};

  return {
    period: "last seven days",
    daysWithMealLogs: days.length,
    dailyAverageOnLoggedDays: days.length > 0 ? {
      calories: round(totals.calories / days.length),
      proteinGrams: round(totals.proteinGrams / days.length),
      carbsGrams: round(totals.carbsGrams / days.length),
      sugarGrams: round(totals.sugarGrams / days.length),
    } : null,
    goals: {
      calories: finiteNumber(goalData.calories),
      proteinGrams: finiteNumber(goalData.proteinGrams),
      carbsGrams: finiteNumber(goalData.carbsGrams),
      sugarGrams: finiteNumber(goalData.sugarGrams),
    },
    dailyTotals: days,
  };
}

/**
 * @param {AdviceModule} module module-specific callable
 * @param {string} systemPrompt advice constraints
 * @param {SummaryLoader} loadSummary module-scoped data loader
 * @return {Function} module callable
 */
function createAdviceCallable(
  module: AdviceModule,
  systemPrompt: string,
  loadSummary: SummaryLoader,
) {
  return onCall(
    {secrets, maxInstances: 3, timeoutSeconds: 60},
    async (request) => {
      const uid = requireUid(request);
      await reserveAdviceRequest(uid, module);
      const summary = await loadSummary(uid);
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
            {role: "system", content: systemPrompt},
            {role: "user", content: JSON.stringify(summary)},
          ],
          max_tokens: 250,
          temperature: 0.3,
        });
      } catch (error) {
        const failure: {
          module: AdviceModule;
          uid: string;
          errorType: string;
          status?: number;
          code?: string;
        } = {
          module,
          uid,
          errorType: error instanceof Error ? error.name : "UnknownError",
        };
        if (error instanceof Error) {
          const apiError = error as Error & {
            status?: unknown;
            code?: unknown;
          };
          if (typeof apiError.status === "number") {
            failure.status = apiError.status;
          }
          if (typeof apiError.code === "string") {
            failure.code = apiError.code;
          }
        }
        logger.error("Azure module advice request failed", failure);
        throw new HttpsError(
          "unavailable",
          "AI advice is unavailable. Check the Azure deployment and quota.",
        );
      }

      const choice = response.choices[0];
      const content = choice?.message.content;
      const advice = typeof content === "string" ? content.trim() : "";
      if (!advice) {
        logger.error("Azure module advice response contained no text", {
          module,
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
}

export const getTasksAdvice = createAdviceCallable(
  "tasks",
  "You help prioritize a user's open tasks. Use only task titles, due dates, " +
    "and labels provided. Identify up to three practical next steps, giving " +
    "earlier deadlines precedence. Do not invent duration, importance, or " +
    "missing details. If there are no open tasks, say that plainly. Keep the " +
    "answer concise and do not provide health or financial advice.",
  loadTaskSummary,
);

export const getHealthAdvice = createAdviceCallable(
  "health",
  "You suggest gentle, general wellness habits using only the supplied " +
    "hydration logs and water goal. Do not diagnose, treat, or recommend " +
    "medical care or a new water target. Do not infer health conditions. " +
    "If there is little data, say so plainly. Keep suggestions low-risk and " +
    "concise, and recommend a clinician for medical concerns.",
  loadHealthSummary,
);

export const getFitnessAdvice = createAdviceCallable(
  "fitness",
  "You give cautious, practical workout suggestions based only on the " +
    "supplied saved routines. Do not assume fitness level, age, or injuries. " +
    "Do not prescribe rapid progression or exercising through pain. " +
    "Encourage " +
    "rest and safe form; advise consulting a qualified professional for " +
    "injury or medical concerns. Keep suggestions concise.",
  loadFitnessSummary,
);

export const getNutritionAdvice = createAdviceCallable(
  "nutrition",
  "You give general, balanced nutrition habit suggestions using only the " +
    "supplied nutrient totals and user-set goals. " +
    "Meal logs may be incomplete. " +
    "Do not diagnose, prescribe restrictive diets, or recommend supplements " +
    "or treatment for medical conditions. If there is little data, say so " +
    "plainly. Keep suggestions concise and encourage a qualified clinician " +
    "for medical or dietary concerns.",
  loadNutritionSummary,
);
