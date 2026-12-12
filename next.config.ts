import type { NextConfig } from "next";

const nextConfig: NextConfig = {
  experimental: process.env.VERCEL
    ? undefined
    : {
        cpus: 2,
        memoryBasedWorkersCount: true,
      },
  async headers() {
    return [
      {
        source: "/downloads/:file*.apk",
        headers: [
          {
            key: "Content-Type",
            value: "application/vnd.android.package-archive",
          },
          {
            key: "Content-Disposition",
            value: 'attachment; filename="akkaraphon-toolkit.apk"',
          },
          {
            key: "Cache-Control",
            value: "public, max-age=3600, must-revalidate",
          },
        ],
      },
    ];
  },
};

export default nextConfig;
