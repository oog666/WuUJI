export class IdUtil {
  private static counter: number = 0;

  static uuid(): string {
    const seed: number = Date.now();
    IdUtil.counter = (IdUtil.counter + 1) % 1000000;
    const rand: number = Math.floor(Math.random() * 0xffffffff);
    const a: string = IdUtil.hex8(seed & 0xffffffff);
    const b: string = IdUtil.hex4(rand & 0xffff);
    const c: string = IdUtil.hex4((rand >>> 16) & 0xffff);
    const d: string = IdUtil.hex4(IdUtil.counter & 0xffff);
    const e: string = IdUtil.hex8((seed >>> 8) * 31 + rand);
    return `${a}-${b}-${c}-${d}-${e}`;
  }

  private static hex8(value: number): string {
    let s: string = Math.floor(Math.abs(value)).toString(16);
    while (s.length < 8) {
      s = `0${s}`;
    }
    return s.substring(s.length - 8);
  }

  private static hex4(value: number): string {
    let s: string = Math.floor(Math.abs(value)).toString(16);
    while (s.length < 4) {
      s = `0${s}`;
    }
    return s.substring(s.length - 4);
  }

  static hashString(input: string): number {
    let hash: number = 0;
    for (let i = 0; i < input.length; i++) {
      hash = (hash * 31 + input.charCodeAt(i)) | 0;
    }
    return Math.abs(hash);
  }

  static stickerTilt(id: string): number {
    const hash: number = IdUtil.hashString(id);
    const span: number = 500;
    const base: number = hash % (span * 2 + 1);
    const degree: number = (base - span) / 100;
    return Math.round(degree * 10) / 10;
  }

  static bytesToHex(bytes: Array<number>): string {
    let out: string = '';
    for (let i = 0; i < bytes.length; i++) {
      let part: string = (bytes[i] & 0xff).toString(16).toUpperCase();
      if (part.length < 2) {
        part = `0${part}`;
      }
      out += part;
    }
    return out;
  }

  static shortCode(label: string): string {
    if (label.length === 0) {
      return 'B-00';
    }
    return label;
  }
}
