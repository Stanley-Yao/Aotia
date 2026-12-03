import { createCrashHandler } from './collector.mjs';

export const handler = createCrashHandler(report => console.log(JSON.stringify(report)));
