import * as path from 'node:path';

/**
 * Finds pandoc, quarto and the TeX engines. VS Code resolves the login
 * shell's environment at startup on macOS and Linux, so `process.env.PATH`
 * already has Homebrew and conda; the standard Mac folders are a fallback for
 * the cases where that resolution fails or times out. Pure: the file check is
 * injected.
 */

/** Where MacTeX, Homebrew and Quarto's installer put binaries (ToolLocator.swift). */
const MAC_DIRECTORIES = ['/Library/TeX/texbin', '/opt/homebrew/bin', '/usr/local/bin', '/Applications/quarto/bin'];

export interface ToolSearch {
  /** The `chalk.markdown.toolDirectory` setting; searched first. */
  extra: string;
  envPath: string;
  platform: NodeJS.Platform;
}

export function searchPath({ extra, envPath, platform }: ToolSearch): string[] {
  const delimiter = platform === 'win32' ? ';' : ':';
  const dirs = [extra, ...envPath.split(delimiter), ...(platform === 'darwin' ? MAC_DIRECTORIES : [])];
  return [...new Set(dirs.map((d) => d.trim()).filter((d) => d !== ''))];
}

export class ToolLocator {
  constructor(
    readonly dirs: string[],
    private readonly isExecutable: (file: string) => boolean,
    private readonly platform: NodeJS.Platform = process.platform,
    /** Windows' PATHEXT: the suffixes a bare command name may carry. */
    private readonly pathExt: string = process.env.PATHEXT ?? '.COM;.EXE;.BAT;.CMD',
  ) {}

  /** Absolute path of `name`, or null. */
  locate(name: string): string | null {
    const join = this.platform === 'win32' ? path.win32.join : path.posix.join;
    // A bare name on Windows is often a POSIX shell script (Git Bash) that spawn cannot run.
    const suffixes = this.platform === 'win32' ? this.pathExt.split(';').filter(Boolean).map((e) => e.toLowerCase()) : [''];
    for (const dir of this.dirs) {
      for (const suffix of suffixes) {
        const candidate = join(dir, name + suffix);
        if (this.isExecutable(candidate)) return candidate;
      }
    }
    return null;
  }

  /** The PATH a compile runs with, so pandoc finds the TeX engine the same way. */
  get environmentPath(): string {
    return this.dirs.join(this.platform === 'win32' ? ';' : ':');
  }
}
