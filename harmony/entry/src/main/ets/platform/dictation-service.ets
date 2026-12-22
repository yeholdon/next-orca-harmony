import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { speechRecognizer } from '@kit.CoreSpeechKit';
import { t } from '../i18n/harmony-i18n';
import {
  DictationCallbacks,
  DictationOptions,
  DictationService,
  KitOperationResult
} from './contracts';
import {
  ASR_ERR_ENGINE_NOT_INITIALIZED,
  AsrCreateEngineSpec,
  buildAsrCreateEngineSpecs,
  clampAsrMaxAudioDurationMs,
  isAsrCreateParamsError,
  resolveAsrLanguage
} from './dictation-params';

const MIC_PERMISSION: Permissions = 'ohos.permission.MICROPHONE';

class DictationError extends Error {
  readonly code: number;

  constructor(message: string, code: number) {
    super(message);
    this.code = code;
  }
}

export class HarmonyDictationService implements DictationService {
  private context: common.UIAbilityContext | null = null;
  private engine: speechRecognizer.SpeechRecognitionEngine | null = null;
  private engineLanguage: string = '';
  private sessionId: string = '';
  private listening: boolean = false;
  private activeCallbacks: DictationCallbacks = {};

  setContext(context: common.UIAbilityContext): void {
    this.context = context;
  }

  getContext(): common.UIAbilityContext | null {
    return this.context;
  }

  isAvailable(): boolean {
    return this.context !== null;
  }

  isListening(): boolean {
    return this.listening;
  }

  async startListening(
    options: DictationOptions,
    callbacks: DictationCallbacks
  ): Promise<KitOperationResult> {
    if (!this.context) {
      return { ok: false, message: t('platform.dictation.notInitialized') };
    }
    const granted = await this.ensureMicrophonePermission(this.context);
    if (!granted) {
      const msg = t('platform.dictation.micPermissionDenied');
      callbacks.onError?.(201, msg);
      return { ok: false, message: msg, code: 201 };
    }

    if (this.listening) {
      await this.stopListening();
    }

    this.activeCallbacks = callbacks;
    const previousSessionId = this.sessionId;

    try {
      const engine = await this.ensureEngine(options.language || 'zh-CN');
      try {
        if (engine.isBusy() && previousSessionId) {
          engine.cancel(previousSessionId);
        }
      } catch {
        // Ignore stale session cleanup errors before starting a fresh dictation session
      }
      this.sessionId = `orca-dictation-${Date.now()}`;
      const listener: speechRecognizer.RecognitionListener = {
        onStart: (_sessionId: string, _eventMessage: string) => {
          this.listening = true;
          this.activeCallbacks.onStateChange?.(true);
        },
        onEvent: (_sessionId: string, _eventCode: number, _eventMessage: string) => {},
        onResult: (_sessionId: string, result: speechRecognizer.SpeechRecognitionResult) => {
          const text = result.result ?? '';
          if (result.isFinal) {
            this.activeCallbacks.onFinalResult?.(text);
          } else {
            this.activeCallbacks.onPartialResult?.(text);
          }
        },
        onComplete: (_sessionId: string, _eventMessage: string) => {
          this.listening = false;
          this.activeCallbacks.onStateChange?.(false);
        },
        onError: (_sessionId: string, errorCode: number, errorMessage: string) => {
          this.listening = false;
          if (errorCode === ASR_ERR_ENGINE_NOT_INITIALIZED) {
            this.engine = null;
            this.engineLanguage = '';
          }
          this.activeCallbacks.onStateChange?.(false);
          this.activeCallbacks.onError?.(errorCode, errorMessage || t('platform.dictation.error'));
        }
      };
      engine.setListener(listener);

      const audioInfo: speechRecognizer.AudioInfo = {
        audioType: 'pcm',
        sampleRate: 16000,
        soundChannel: 1,
        sampleBit: 16
      };
      const extraParams: Record<string, Object> = {
        'recognitionMode': 0,
        'vadBegin': 2000,
        'vadEnd': 3000,
        'maxAudioDuration': clampAsrMaxAudioDurationMs(options.maxAudioDurationMs)
      };
      const startParams: speechRecognizer.StartParams = {
        sessionId: this.sessionId,
        audioInfo,
        extraParams
      };
      engine.startListening(startParams);
      this.listening = true;
      callbacks.onStateChange?.(true);
      return { ok: true, message: t('platform.dictation.started') };
    } catch (err) {
      this.listening = false;
      callbacks.onStateChange?.(false);
      const code = err instanceof DictationError
        ? err.code
        : ((err as BusinessError).code ?? -1);
      if (code === ASR_ERR_ENGINE_NOT_INITIALIZED) {
        this.engine = null;
        this.engineLanguage = '';
      }
      const msg = (err as BusinessError).message || t('platform.dictation.unsupported');
      callbacks.onError?.(code, msg);
      return { ok: false, message: msg, code };
    }
  }

  async stopListening(): Promise<void> {
    if (!this.engine || !this.sessionId) {
      this.listening = false;
      this.activeCallbacks.onStateChange?.(false);
      return;
    }
    try {
      this.engine.finish(this.sessionId);
    } catch {
      // ignore
    } finally {
      this.listening = false;
      this.activeCallbacks.onStateChange?.(false);
    }
  }

  async cancel(): Promise<void> {
    if (!this.engine || !this.sessionId) {
      this.listening = false;
      this.activeCallbacks.onStateChange?.(false);
      return;
    }
    try {
      this.engine.cancel(this.sessionId);
    } catch {
      // ignore
    } finally {
      this.listening = false;
      this.activeCallbacks.onStateChange?.(false);
    }
  }

  private buildCreateEngineParams(spec: AsrCreateEngineSpec): speechRecognizer.CreateEngineParams {
    if (spec.locate !== undefined || spec.recognizerMode !== undefined) {
      const extraParams: Record<string, Object> = {};
      if (spec.locate !== undefined) {
        extraParams['locate'] = spec.locate;
      }
      if (spec.recognizerMode !== undefined) {
        extraParams['recognizerMode'] = spec.recognizerMode;
      }
      return {
        language: spec.language,
        online: spec.online,
        extraParams
      };
    }
    return {
      language: spec.language,
      online: spec.online
    };
  }

  private async ensureEngine(language: string): Promise<speechRecognizer.SpeechRecognitionEngine> {
    const resolvedLanguage = resolveAsrLanguage(language);
    if (this.engine && this.engineLanguage === resolvedLanguage) {
      return this.engine;
    }
    if (this.engine) {
      try {
        this.engine.shutdown();
      } catch {
        // Ignore shutdown errors before recreating engine for new language
      }
      this.engine = null;
      this.engineLanguage = '';
    }

    const specs = buildAsrCreateEngineSpecs(language);
    let lastErrorCode: number = -1;
    let lastErrorMessage: string = '';

    for (let i = 0; i < specs.length; i++) {
      const createParams = this.buildCreateEngineParams(specs[i]);
      try {
        this.engine = await speechRecognizer.createEngine(createParams);
        this.engineLanguage = resolvedLanguage;
        return this.engine;
      } catch (err) {
        const error = err as BusinessError;
        lastErrorCode = error.code ?? -1;
        lastErrorMessage = error.message || '';
        const hasFallback = i + 1 < specs.length;
        if (!hasFallback || !isAsrCreateParamsError(error.code, error.message)) {
          break;
        }
      }
    }

    throw new DictationError(lastErrorMessage || t('platform.dictation.unsupported'), lastErrorCode);
  }

  async ensureMicrophonePermission(contextOverride?: common.UIAbilityContext): Promise<boolean> {
    const targetContext = contextOverride ?? this.context;
    if (!targetContext) {
      return false;
    }
    try {
      const atManager = abilityAccessCtrl.createAtManager();
      const result = await atManager.requestPermissionsFromUser(targetContext, [MIC_PERMISSION]);
      return result.authResults.length > 0 && result.authResults[0] === 0;
    } catch {
      return false;
    }
  }
}
