import { useCallback, useEffect, useRef } from 'react';
import { transcribeAudio } from '../lib/api';

/**
 * Hands-free listening: record from the mic until the speaker pauses, then
 * transcribe. Speech is detected by loudness (RMS) against the room's own
 * noise floor, measured during the first moments of each listen.
 */

const CALIBRATE_MS = 400;
const MIN_THRESHOLD = 0.015;
const NOISE_MULTIPLIER = 3;
const SILENCE_AFTER_SPEECH_MS = 1300;
const MIN_SPEECH_MS = 300;
const MAX_UTTERANCE_MS = 30_000;
const POLL_MS = 50;

export type ListenPhase = 'waiting' | 'hearing' | 'transcribing';

export function useVoiceActivity() {
  const cancelRef = useRef<(() => void) | null>(null);

  const cancel = useCallback(() => {
    cancelRef.current?.();
    cancelRef.current = null;
  }, []);

  useEffect(() => cancel, [cancel]);

  /**
   * Listen for one utterance. Resolves with its transcript, '' when nothing
   * usable was heard, or null when cancelled.
   */
  const listen = useCallback(
    async (onPhase?: (phase: ListenPhase) => void): Promise<string | null> => {
      cancel();
      const stream = await navigator.mediaDevices.getUserMedia({
        audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true },
      });
      const AudioCtx =
        window.AudioContext ??
        (window as unknown as { webkitAudioContext: typeof AudioContext }).webkitAudioContext;
      const ctx = new AudioCtx();
      const source = ctx.createMediaStreamSource(stream);
      const analyser = ctx.createAnalyser();
      analyser.fftSize = 2048;
      source.connect(analyser);
      const samples = new Float32Array(analyser.fftSize);

      const recorder = new MediaRecorder(stream);
      const chunks: Blob[] = [];
      recorder.ondataavailable = (e) => {
        if (e.data.size > 0) chunks.push(e.data);
      };
      recorder.start(250);

      let timer: ReturnType<typeof setInterval> | null = null;
      const cleanup = () => {
        if (timer) clearInterval(timer);
        timer = null;
        if (recorder.state !== 'inactive') recorder.stop();
        stream.getTracks().forEach((t) => t.stop());
        void ctx.close();
      };

      const outcome = await new Promise<'speech' | 'none' | 'cancelled'>((resolve) => {
        const started = Date.now();
        let noiseSum = 0;
        let noiseCount = 0;
        let threshold = MIN_THRESHOLD;
        let speechStart = 0;
        let lastLoud = 0;

        cancelRef.current = () => resolve('cancelled');
        onPhase?.('waiting');

        timer = setInterval(() => {
          analyser.getFloatTimeDomainData(samples);
          let sum = 0;
          for (const s of samples) sum += s * s;
          const rms = Math.sqrt(sum / samples.length);
          const now = Date.now();

          if (now - started < CALIBRATE_MS) {
            noiseSum += rms;
            noiseCount += 1;
            return;
          }
          if (noiseCount > 0) {
            threshold = Math.max(MIN_THRESHOLD, (noiseSum / noiseCount) * NOISE_MULTIPLIER);
            noiseCount = 0;
          }

          if (rms > threshold) {
            if (!speechStart) {
              speechStart = now;
              onPhase?.('hearing');
            }
            lastLoud = now;
          }
          if (speechStart && now - lastLoud > SILENCE_AFTER_SPEECH_MS) {
            resolve(lastLoud - speechStart >= MIN_SPEECH_MS ? 'speech' : 'none');
          } else if (speechStart && now - speechStart > MAX_UTTERANCE_MS) {
            resolve('speech');
          }
        }, POLL_MS);
      });
      cancelRef.current = null;

      const stopped = new Promise<void>((r) => {
        if (recorder.state === 'inactive') r();
        else recorder.addEventListener('stop', () => r(), { once: true });
      });
      cleanup();
      await stopped;

      if (outcome === 'cancelled') return null;
      if (outcome === 'none') return '';

      onPhase?.('transcribing');
      const blob = new Blob(chunks, { type: recorder.mimeType || 'audio/webm' });
      const result = await transcribeAudio(blob);
      return result.text.trim();
    },
    [cancel],
  );

  return { listen, cancel };
}
