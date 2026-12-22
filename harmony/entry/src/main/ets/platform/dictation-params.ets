// Pure CoreSpeechKit ASR parameter builders & validation helpers.
// Kept free of @kit.* imports so local Hypium unit tests can exercise them directly.

/**
 * Per HarmonyOS SDK `@hms.ai.speechRecognizer.d.ts` (API 11-26):
 * - `language`: only `'zh-CN'` is supported (handles Mandarin + mixed English terms).
 * - `online`: `1` (offline) is the only supported mode.
 * - `extraParams.locate`: optional, defaults to `'CN'`; only `'CN'` is supported.
 * - `extraParams.recognizerMode`: optional, defaults to `'short'`; `'short'` or `'long'` supported.
 */
export const ASR_SUPPORTED_LANGUAGE: string = 'zh-CN';
export const ASR_SUPPORTED_LOCATE: string = 'CN';
export const ASR_OFFLINE_MODE: number = 1;
export const ASR_RECOGNIZER_MODE_SHORT: string = 'short';

export const ASR_MIN_SHORT_DURATION_MS: number = 20000;
export const ASR_MAX_SHORT_DURATION_MS: number = 60000;

export const ASR_ERR_PARAM_INVALID: number = 401;
export const ASR_ERR_CREATE_ENGINE_FAILED: number = 1002200001;
export const ASR_ERR_ENGINE_BUSY: number = 1002200006;
export const ASR_ERR_ENGINE_NOT_INITIALIZED: number = 1002200007;

export interface AsrCreateEngineSpec {
  language: string;
  online: number;
  locate?: string;
  recognizerMode?: string;
}

/**
 * Resolves any UI/caller locale (e.g. `en-US`, `zh-Hant`, `ja-JP`, `zh-CN`, empty)
 * to the locale supported by HarmonyOS CoreSpeechKit `speechRecognizer`.
 */
export function resolveAsrLanguage(_requestedLanguage?: string): string {
  return ASR_SUPPORTED_LANGUAGE;
}

/**
 * Builds ordered `CreateEngineParams` candidates for `speechRecognizer.createEngine`:
 * 1. Canonical SDK configuration (`language: 'zh-CN'`, `online: 1`, `locate: 'CN'`, `recognizerMode: 'short'`).
 * 2. Minimal SDK configuration omitting optional `extraParams` (relies on system defaults)
 *    as a fallback if a specific ROM rejects optional `extraParams` keys.
 */
export function buildAsrCreateEngineSpecs(requestedLanguage?: string): AsrCreateEngineSpec[] {
  const language = resolveAsrLanguage(requestedLanguage);
  return [
    {
      language,
      online: ASR_OFFLINE_MODE,
      locate: ASR_SUPPORTED_LOCATE,
      recognizerMode: ASR_RECOGNIZER_MODE_SHORT
    },
    {
      language,
      online: ASR_OFFLINE_MODE
    }
  ];
}

export function isAsrCreateParamsError(code?: number, message?: string): boolean {
  if (code === ASR_ERR_PARAM_INVALID || code === ASR_ERR_CREATE_ENGINE_FAILED) {
    return true;
  }
  const lower = (message ?? '').toLowerCase();
  return lower.includes('createengineparams') || lower.includes('param');
}

export function clampAsrMaxAudioDurationMs(requestedMs?: number): number {
  if (requestedMs === undefined || !Number.isFinite(requestedMs)) {
    return ASR_MAX_SHORT_DURATION_MS;
  }
  if (requestedMs < ASR_MIN_SHORT_DURATION_MS) {
    return ASR_MIN_SHORT_DURATION_MS;
  }
  if (requestedMs > ASR_MAX_SHORT_DURATION_MS) {
    return ASR_MAX_SHORT_DURATION_MS;
  }
  return Math.floor(requestedMs);
}
