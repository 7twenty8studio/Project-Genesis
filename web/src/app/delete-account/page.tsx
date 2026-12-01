import type { Metadata } from "next";
import { BrandBar, SiteFooter } from "@/components/Brand";
import { SignInButtons, SignOutButton } from "@/components/SignIn";
import { currentSession } from "@/lib/auth";
import { translator } from "@/lib/i18n";
import { requestLang } from "@/lib/prefs.server";

// Google Play's account deletion page: anyone can delete their Versely
// account here without the app (the apps have Account › Delete Account).
export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Delete your account · Versely" };

type Props = { searchParams: Promise<{ status?: string; signin?: string }> };

export default async function DeleteAccountPage({ searchParams }: Props) {
  const lang = await requestLang();
  const t = translator(lang);
  const { status, signin } = await searchParams;
  const session = await currentSession();

  const notice =
    status === "deleted"
      ? t("Your Versely account and everything in it have been deleted.")
      : status === "failed"
        ? t("Your account couldn't be deleted. Please try again, or write to us from the app's Settings › Send Feedback.")
        : status === "confirm"
          ? t("Type DELETE to confirm.")
          : status === "signin"
            ? t("Sign in again to delete your account.")
            : null;

  return (
    <div className="min-h-screen bg-background">
      <BrandBar width="max-w-3xl">
        {session ? <SignOutButton next="/delete-account" t={t} /> : null}
      </BrandBar>
      <main className="mx-auto max-w-3xl px-4 pb-24 pt-10 sm:px-6">
        <h1 className="text-3xl font-semibold tracking-tight">{t("Delete your Versely account")}</h1>
        <p className="mt-4 text-lg leading-relaxed text-muted">
          {t("You can delete your account in the Versely app (Settings › Account › Delete Account) or here. Deleting it can't be undone.")}
        </p>

        {notice ? (
          <p role={status === "deleted" ? "status" : "alert"} className="mt-6 rounded-2xl border border-border bg-surface-2 p-4">
            {notice}
          </p>
        ) : null}

        <h2 className="mt-10 text-xl font-semibold">{t("What is deleted")}</h2>
        <ul className="mt-3 list-disc space-y-2 pl-6 leading-relaxed">
          <li>{t("Your account: your email address, name and sign-in.")}</li>
          <li>{t("Your notes, highlights, bookmarks, prayers, sermon notes, reading plans and verses you're memorizing.")}</li>
          <li>{t("Your group memberships, posts and prayers in groups, and churches you own.")}</li>
          <li>{t("Your Premium and supporter records. A subscription isn't canceled by deleting your account: cancel it in Google Play or in your Apple Account's subscriptions.")}</li>
        </ul>
        <p className="mt-4 leading-relaxed text-muted">
          {t("Everything is deleted at once, with nothing kept. Feedback you sent stays, without your name. Crash reports never had your name or account.")}
        </p>

        <h2 className="mt-10 text-xl font-semibold">{t("Files you attached")}</h2>
        <p className="mt-3 leading-relaxed text-muted">
          {t("Photos, recordings and other files attached to prayers and sermon notes are kept in your own iCloud or Google Drive, which Versely can't read. Deleting your account in the app removes them too. After deleting here, you can remove them yourself: on Android, Google Drive › Settings › Manage apps › Versely › Delete hidden app data; on iPhone, Settings › your name › iCloud › Manage Storage › Versely.")}
        </p>

        <div className="mt-10 rounded-3xl border border-border bg-surface p-6">
          {session ? (
            <form method="post" action="/delete-account/confirm" className="flex flex-col gap-4">
              <label htmlFor="confirm" className="font-medium">
                {t("Type DELETE to confirm.")}
              </label>
              <input
                id="confirm"
                name="confirm"
                autoComplete="off"
                required
                className="min-h-12 w-full max-w-xs rounded-2xl border border-border bg-background px-4 text-base focus:border-accent focus:outline-none focus:ring-2 focus:ring-accent/30"
              />
              <button
                type="submit"
                className="inline-flex min-h-12 w-fit items-center justify-center rounded-full bg-red-700 px-6 text-base font-medium text-white hover:bg-red-800"
              >
                {t("Delete my account")}
              </button>
            </form>
          ) : (
            <div className="max-w-sm">
              <p className="mb-4 leading-relaxed">{t("Sign in with the account you use in Versely to delete it.")}</p>
              <SignInButtons next="/delete-account" t={t} status={signin} />
            </div>
          )}
        </div>
      </main>
      <SiteFooter t={t} />
    </div>
  );
}
