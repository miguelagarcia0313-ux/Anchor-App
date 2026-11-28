import {setGlobalOptions} from "firebase-functions";

// Cost control: max containers per function.
setGlobalOptions({maxInstances: 10});

export {
  createLinkToken,
  exchangePublicToken,
  syncTransactions,
} from "./plaid.js";

export {getFinanceAdvice} from "./finance_advice.js";

export {
  getFitnessAdvice,
  getHealthAdvice,
  getNutritionAdvice,
  getTasksAdvice,
} from "./module_advice.js";
