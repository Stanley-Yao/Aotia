import type { NextConfig } from 'next';
const config: NextConfig = {
  ...(process.env.STATIC_EXPORT === '1'
    ? { output: 'export', trailingSlash: true, images: { unoptimized: true } }
    : { async redirects() { return [{ source: '/', destination: '/en', permanent: true }]; } }),
};
export default config;
