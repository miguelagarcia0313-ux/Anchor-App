import {HttpsError, CallableRequest} from "firebase-functions/https";

/**
 * @param {CallableRequest<unknown>} request incoming callable
 * @return {string} the authenticated caller's UID
 */
export function requireUid(request: CallableRequest<unknown>): string {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError("unauthenticated", "Sign in first.");
  return uid;
}
