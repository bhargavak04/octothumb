// Small helpers for talking to Android. You don't need to change this file.
import { spawn, execFile } from 'node:child_process';
import { openSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { promisify } from 'node:util';

const run = promisify(execFile);
const ROOT = process.env.OCTOTHUMB_HOME ?? join(homedir(), 'Library/Application Support/Octothumb');
const DEVICE = 'emulator-5554';

// Use Octothumb's own Android.
const env = {
  ...process.env,
  ANDROID_SDK_ROOT: join(ROOT, '.sdk'),
  ANDROID_HOME: join(ROOT, '.sdk'),
  ANDROID_USER_HOME: join(ROOT, '.android'),
  ANDROID_EMULATOR_HOME: join(ROOT, '.android'),
  ANDROID_AVD_HOME: join(ROOT, '.android/avd'),
};
// The MoltenVK driver hides Free Fire's menus, so never pick it up by accident.
delete env.ANDROID_EMU_VK_SELECT_ICD;

export const LOG_FILE = join(ROOT, 'logs/emulator.log');

export const sleep = (ms) => new Promise((done) => setTimeout(done, ms));

// Run one adb command and return its text. Gives up after 5 seconds.
export async function adb(...args) {
  const { stdout } = await run(join(ROOT, '.sdk/platform-tools/adb'), ['-s', DEVICE, ...args], { env, timeout: 5000 });
  return stdout.trim();
}

// Is an emulator already using our device name?
export async function isAlreadyRunning() {
  try { return (await adb('get-state')) !== ''; } catch { return false; }
}

// Start Android. Returns the running process.
export function launch({ showWindow = false } = {}) {
  const args = ['-avd', 'octo', '-port', '5554', '-gpu', 'host', '-no-metrics', '-no-snapshot',
    // Lets our window get pictures and send touches. Only programs that know the secret token may connect.
    '-grpc', '8554', '-grpc-use-token'];
  if (!showWindow) args.push('-no-window');
  const log = openSync(LOG_FILE, 'w');
  // detached: Ctrl+C reaches only our script, so we can shut Android down properly.
  const child = spawn(join(ROOT, '.sdk/emulator/emulator'), args, { env, detached: true, stdio: ['ignore', log, log] });
  child.on('error', (error) => console.error(`Could not start the emulator: ${error.message}`));
  if (child.pid) writeFileSync(join(ROOT, 'logs/emulator.pid'), String(child.pid));
  return child;
}

export const isRunning = (child) => child.pid !== undefined && child.exitCode === null && child.signalCode === null;

// Ask Android one question: "have you finished starting?"
// Android sets sys.boot_completed to 1 when it has. Before that it is empty,
// or adb fails because Android can't answer yet. Both mean "not yet".
export async function isBooted() {
  try { return (await adb('shell', 'getprop', 'sys.boot_completed')) === '1'; } catch { return false; }
}

// Memory Android really uses on the Mac, in MB, as Activity Monitor counts it.
export async function memoryMB(child) {
  const { stdout } = await run('footprint', ['-f', 'bytes', '-p', String(child.pid)], { timeout: 20000 });
  const match = stdout.match(/Footprint:\s*(\d+)\s*B/);
  return match ? Math.round(Number(match[1]) / 1024 / 1024) : null;
}

// Save Android's files, ask it to stop, and wait up to 30 seconds.
export async function stop(child) {
  await adb('shell', 'sync').catch(() => {});
  await adb('emu', 'kill').catch(() => child.kill('SIGTERM'));
  for (let i = 0; i < 60 && isRunning(child); i++) await sleep(500);
  return !isRunning(child);
}
