export {};

declare global {
  interface Window {
    ksu?: {
      exec: (cmd: string, args?: string, cb?: string) => void;
      moduleInfo?: () => string;
    };
    [key: string]: any;
  }
}
