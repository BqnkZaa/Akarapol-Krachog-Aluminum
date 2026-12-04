/**
 * src/proxy.ts (Next.js 16 Route Proxy)
 * Optimistic session-cookie gate for `/erp/*` routes only.
 * Public routes (`/download`, `/downloads/*`, `/api/*`, `/login`, `/formula-studio`, `/`)
 * pass through without blocking. Cryptographic session & RBAC checks run in Server Components and API routes.
 */

import { NextResponse } from "next/server";
import type { NextRequest } from "next/server";

const ERP_SESSION_COOKIE = "erp_session";

export function proxy(request: NextRequest) {
  const { pathname, search } = request.nextUrl;

  if (pathname.startsWith("/erp")) {
    const token = request.cookies.get(ERP_SESSION_COOKIE)?.value;
    if (!token) {
      const loginUrl = new URL("/login", request.url);
      loginUrl.searchParams.set("next", `${pathname}${search}`);
      return NextResponse.redirect(loginUrl);
    }
  }

  return NextResponse.next();
}

export const config = {
  matcher: ["/erp/:path*"],
};
