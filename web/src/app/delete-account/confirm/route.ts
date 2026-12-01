// POST /delete-account/confirm (the form on /delete-account): deletes the
// signed-in person's account with the same Edge Function the apps use, then
// ends the session. Only from this site's own form, and only once the person
// has typed DELETE.
import { NextResponse, type NextRequest } from "next/server";
import { deleteAccount } from "@/lib/supabase";
import { cookieOptions, decodeSession, SESSION_COOKIE } from "@/lib/session";

export async function POST(request: NextRequest) {
  const back = (status: string) => {
    const response = NextResponse.redirect(new URL(`/delete-account?status=${status}`, request.nextUrl.origin), 303);
    response.headers.set("Cache-Control", "no-store");
    return response;
  };
  const origin = request.headers.get("origin");
  if (origin && origin !== request.nextUrl.origin) return back("failed");
  const session = decodeSession(request.cookies.get(SESSION_COOKIE)?.value);
  if (!session) return back("signin");
  const form = await request.formData().catch(() => null);
  const typed = typeof form?.get("confirm") === "string" ? (form.get("confirm") as string) : "";
  if (!confirmsDeletion(typed)) return back("confirm");
  if (!(await deleteAccount(session))) return back("failed");
  const response = back("deleted");
  response.cookies.set(SESSION_COOKIE, "", cookieOptions(0));
  return response;
}

/** DELETE in any case, or its Spanish or Portuguese word, spaces aside. */
function confirmsDeletion(typed: string): boolean {
  return ["DELETE", "ELIMINAR", "EXCLUIR"].includes(typed.trim().toUpperCase());
}
