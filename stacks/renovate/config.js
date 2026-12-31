// Self-hosted Renovate: which repos to run on and how to talk to GitHub. What it updates
// (and how) lives in each repo's own renovate.json.
module.exports = {
  platform: "github",
  repositories: ["isolife/nix-gielinor"],
  autodiscover: false,
  onboarding: false, // no onboarding PR: the repo already has renovate.json
  requireConfig: "required",
  gitAuthor: "Renovate <renovate@isocloud.xyz>",
  // Safe by default: "full" logs everything it would do and changes nothing.
  dryRun: process.env.RENOVATE_LIVE === "1" ? null : "full",
};
