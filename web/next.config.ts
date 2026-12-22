import type { NextConfig } from "next";

import { STATIC_SECURITY_HEADERS } from "./lib/securityHeaders";

const nextConfig: NextConfig = {
  // Emit a self-contained server bundle (.next/standalone) for the Docker image.
  output: "standalone",
  // pg is a server-only dependency; keep it external to the bundle.
  serverExternalPackages: ["pg", "@apple/app-store-server-library"],
  outputFileTracingIncludes: {
    "/api/app-store/notifications/*": ["./certificates/apple/*.cer"],
  },
  // Every response, every mode. The Content-Security-Policy is per request
  // (it carries a nonce), so proxy.ts sets that one.
  async headers() {
    return [{ source: "/:path*", headers: STATIC_SECURITY_HEADERS }];
  },
  // No "X-Powered-By: Next.js".
  poweredByHeader: false,
  // scripts/business-demo.mjs runs the viewer in development for people who
  // only want to look, without Next's own badge in the corner.
  ...(process.env.WEB_DEMO_QUIET === "true" && { devIndicators: false as const }),
};

export default nextConfig;
