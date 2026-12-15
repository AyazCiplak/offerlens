import path from "node:path";
import type { NextConfig } from "next";

const nextConfig: NextConfig = {
  // Build a self-contained server (.next/standalone/…/server.js) for the container image.
  output: "standalone",
  // Trace files from the repo root so workspace packages (packages/*) are included.
  outputFileTracingRoot: path.join(import.meta.dirname, "../.."),
  // Agent instructions live in the repo's CLAUDE.md; don't let `next dev` write AGENTS.md.
  agentRules: false,
  experimental: {
    agentUpgrade: false,
  },
  cacheComponents: true,
  partialPrefetching: true,
  turbopack: {
    rules: {
      "*.css": {
        loaders: ["@tailwindcss/turbopack"],
        as: "*.css",
      },
    },
  },
};

export default nextConfig;
