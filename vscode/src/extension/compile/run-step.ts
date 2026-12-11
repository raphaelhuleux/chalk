import { spawn } from 'node:child_process';

export const STEP_TIMEOUT_MS = 10 * 60 * 1000;

export interface RunStepOptions {
  /** A short name for the log lines. */
  name: string;
  command: string;
  args: string[];
  cwd: string;
  /** Laid over `process.env`. */
  env?: Record<string, string>;
  /** Every log line and chunk of output, in order. */
  log: (text: string) => void;
}

/** One process, stdout and stderr streamed to `log`. Resolves with the exit
 *  code; -1 when it could not start. */
export function runStep({ name, command, args, cwd, env = {}, log }: RunStepOptions): Promise<number> {
  return new Promise((resolve) => {
    log(`[chalk] $ ${command} ${args.join(' ')}  (cwd: ${cwd})\n`);
    // Node refuses to spawn a Windows .cmd/.bat without a shell, and the shell
    // splits on spaces, so each word is quoted for cmd.exe.
    const viaShell = process.platform === 'win32' && /\.(cmd|bat)$/i.test(command);
    const quote = (s: string): string => (/[\s"&|<>^]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s);
    const child = spawn(viaShell ? quote(command) : command, viaShell ? args.map(quote) : args, {
      cwd,
      // max_print_line mirrors LW: keeps TeX from hard-wrapping log lines.
      env: { ...process.env, ...env, max_print_line: '10000' },
      shell: viaShell,
    });
    const timer = setTimeout(() => {
      log(`[chalk] ${name} timed out after ${STEP_TIMEOUT_MS / 60000} min — killing.\n`);
      child.kill();
    }, STEP_TIMEOUT_MS);
    child.stdout?.on('data', (d: Buffer) => log(d.toString()));
    child.stderr?.on('data', (d: Buffer) => log(d.toString()));
    child.on('error', (e) => {
      clearTimeout(timer);
      log(`[chalk] failed to spawn ${command}: ${e.message}\n`);
      resolve(-1);
    });
    child.on('close', (code) => {
      clearTimeout(timer);
      resolve(code ?? -1);
    });
  });
}
