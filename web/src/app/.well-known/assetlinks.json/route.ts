// Android App Links: sermon links (https://versely.7twenty8studio.com/s/…)
// open Versely for Android when it's installed. The manifest's autoVerify
// intent filter checks this file against Play's app signing key
// (config.androidSha256), so a build signed by Play opens the links.
import { config } from "@/config";

export const dynamic = "force-static";

export function GET() {
  const fingerprints = config.androidSha256
    .split(",")
    .map((f) => f.trim().toUpperCase())
    .filter(Boolean);
  const body = fingerprints.length
    ? [
        {
          relation: ["delegate_permission/common.handle_all_urls"],
          target: { namespace: "android_app", package_name: config.androidPackage, sha256_cert_fingerprints: fingerprints },
        },
      ]
    : [];
  return Response.json(body, { headers: { "Cache-Control": "public, max-age=3600" } });
}
