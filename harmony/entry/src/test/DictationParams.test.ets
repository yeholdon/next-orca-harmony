import { describe, expect, it } from '@ohos/hypium';
import {
  ASR_ERR_CREATE_ENGINE_FAILED,
  ASR_ERR_ENGINE_BUSY,
  ASR_ERR_PARAM_INVALID,
  ASR_MAX_SHORT_DURATION_MS,
  ASR_MIN_SHORT_DURATION_MS,
  ASR_OFFLINE_MODE,
  ASR_RECOGNIZER_MODE_SHORT,
  ASR_SUPPORTED_LANGUAGE,
  ASR_SUPPORTED_LOCATE,
  buildAsrCreateEngineSpecs,
  clampAsrMaxAudioDurationMs,
  isAsrCreateParamsError,
  resolveAsrLanguage
} from '../main/ets/platform/dictation-params';

export default function dictationParamsTest(): void {
  describe('CoreSpeechKit ASR CreateEngineParams safety', () => {
    it('always resolves unsupported UI locales to CoreSpeechKit supported zh-CN', 0, () => {
      expect(resolveAsrLanguage('zh-CN')).assertEqual(ASR_SUPPORTED_LANGUAGE);
      expect(resolveAsrLanguage('en-US')).assertEqual(ASR_SUPPORTED_LANGUAGE);
      expect(resolveAsrLanguage('zh-Hant')).assertEqual(ASR_SUPPORTED_LANGUAGE);
      expect(resolveAsrLanguage('ja-JP')).assertEqual(ASR_SUPPORTED_LANGUAGE);
      expect(resolveAsrLanguage('')).assertEqual(ASR_SUPPORTED_LANGUAGE);
      expect(resolveAsrLanguage(undefined)).assertEqual(ASR_SUPPORTED_LANGUAGE);
    });

    it('builds canonical CN/short CreateEngineParams with minimal fallback and never sends locate=US', 0, () => {
      const specs = buildAsrCreateEngineSpecs('en-US');
      expect(specs.length).assertEqual(2);

      expect(specs[0].language).assertEqual('zh-CN');
      expect(specs[0].online).assertEqual(ASR_OFFLINE_MODE);
      expect(specs[0].locate).assertEqual(ASR_SUPPORTED_LOCATE);
      expect(specs[0].recognizerMode).assertEqual(ASR_RECOGNIZER_MODE_SHORT);

      expect(specs[1].language).assertEqual('zh-CN');
      expect(specs[1].online).assertEqual(ASR_OFFLINE_MODE);
      expect(specs[1].locate === undefined).assertTrue();
      expect(specs[1].recognizerMode === undefined).assertTrue();
    });

    it('detects CreateEngineParams errors for fallback without misclassifying busy errors', 0, () => {
      expect(isAsrCreateParamsError(ASR_ERR_CREATE_ENGINE_FAILED, 'Asr CreateEngineParams is wrong!')).assertTrue();
      expect(isAsrCreateParamsError(ASR_ERR_PARAM_INVALID, 'The parameter check failed')).assertTrue();
      expect(isAsrCreateParamsError(-1, 'Asr CreateEngineParams is wrong!')).assertTrue();
      expect(isAsrCreateParamsError(ASR_ERR_ENGINE_BUSY, 'The engine is busy')).assertFalse();
    });

    it('clamps maxAudioDuration to CoreSpeechKit short mode range', 0, () => {
      expect(clampAsrMaxAudioDurationMs(undefined)).assertEqual(ASR_MAX_SHORT_DURATION_MS);
      expect(clampAsrMaxAudioDurationMs(5000)).assertEqual(ASR_MIN_SHORT_DURATION_MS);
      expect(clampAsrMaxAudioDurationMs(120000)).assertEqual(ASR_MAX_SHORT_DURATION_MS);
      expect(clampAsrMaxAudioDurationMs(35000)).assertEqual(35000);
    });
  });
}
