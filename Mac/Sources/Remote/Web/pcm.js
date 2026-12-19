// The browser may select 44.1 or 48 kHz even when a lower rate was requested.
// Carry fractional phase between render quanta to avoid drift.
class VoicePCM extends AudioWorkletProcessor {
  constructor() {
    super();
    this.phase = this.sum = this.count = this.offset = 0;
    this.frame = new DataView(new ArrayBuffer(640));
  }
  process(inputs) {
    const samples = inputs[0]?.[0];
    if (!samples) return true;
    for (const sample of samples) {
      this.sum += sample;
      this.count++;
      this.phase += 16000;
      if (this.phase < sampleRate) continue;
      this.phase -= sampleRate;
      const scaled = Math.round(32768 * this.sum / this.count);
      this.frame.setInt16(this.offset, Math.max(-32768, Math.min(32767, scaled)), true);
      this.offset += 2;
      this.sum = this.count = 0;
      if (this.offset === 640) {
        const packet = this.frame.buffer;
        this.port.postMessage(packet, [packet]);
        this.frame = new DataView(new ArrayBuffer(640));
        this.offset = 0;
      }
    }
    // Leave output silent. Local monitoring would feed the mic back into itself.
    return true;
  }
}
registerProcessor('voice-pcm', VoicePCM);
