# Changelog

[0.2.2]
* Update HarnessRouter Community Edition to 0.41.32 (from 0.41.29, through 0.41.30 and 0.41.31). Upstream's release notes: https://github.com/HarnessRouter/harnessrouter/releases
* **Changed upstream:** an environment's source is now limited in total, to 2 GiB and 100,000 entries across every write and import. A source already past the limit can shrink but not grow. A git import stops after 2 GiB of download or 10 minutes, and its files are checked against the import limits before they are checked out. The settings are `HR_ENV_SOURCE_MAX_BYTES`, `HR_ENV_SOURCE_MAX_ENTRIES` and `HR_ENV_GIT_MAX_BYTES` in `/app/data/env`. While a git import runs it can use up to 4 GiB in `/tmp`.
* **Changed upstream:** requests that were misread or failed with a server error are now refused. Arguments to the connected-service and browser tools must be whole numbers or true/false where that is what they mean (before, `"false"` could count as true, and a request to merge pull request 7.9 merged number 7). Wrong-shaped memory fields, list cursors and environment import bodies get a 422, and a malformed MCP request gets a 400.
* System One turns no longer fail on a harness that has a memory. The memory is not offered to System One, and the reply says so.
* Commands an agent left running in its terminals are now stopped when the turn ends.
* The memory editor in the console no longer loses the last edits when a record or the tab closes, or the connection drops.
* ElevenLabs speech: the voices ElevenLabs is retiring now answer with their replacements, so their tone may differ, and the default voice changes from George to Eldrin.
* Twenty models are added to the catalogue. `grok-build-0.1` is removed because xAI ended it on 2026-11-19: choose another model for anything that names it.
* The built-in skills and the pinned agent command-line tool versions are unchanged.
* Upstream's release notes for these three releases list no security fixes.
* Node.js 22.23.4 to 22.23.5, a security release (HTTP/2, TLS and others).
* **Known problem, unchanged:** through the web address a request body is cut at 10 MiB. Saving a larger file reports success but stores only the first 10 MiB, and a larger archive import is refused. Check the size of anything large that you save this way.

[0.2.1]
* Update HarnessRouter Community Edition to 0.41.29 (from 0.41.16). Upstream's release notes: https://github.com/HarnessRouter/harnessrouter/releases
* Importing an archive into an environment no longer empties it when the archive turns out to be bad, and unpacking is capped (2 GiB and 100,000 entries by default).
* A database connection string or git clone address on IPv6 is read correctly, and internal IPv6 addresses are still refused.
* **Changed upstream:** an input that cannot reach the agent, such as an image given by URL, is now refused with a 400 instead of being dropped silently.
* An interrupted turn can be resumed, and a failed turn says whether the key, the model, the quota or a rate limit was the cause.
* The built-in skills are unchanged.
* **Known problem, not new in this release as far as the settings show:** through the web address a request body is cut
  at 10 MiB. Saving a larger file reports success but stores only the first 10 MiB, and a larger archive import is
  refused. Check the size of anything large that you save this way.

[0.2.0]
* Update HarnessRouter Community Edition to 0.41.16 (from 0.37.13). Upstream's release notes: https://github.com/HarnessRouter/harnessrouter/releases
* **Security: 0.1.0 was affected by upstream advisories fixed in this span.** Among them: GHSA-2464-fhr4-w9xw and GHSA-2xp9-vwfh-vxw4 (remote code execution in the console's image optimiser, without signing in; the optimiser is now off), and the critical fix in upstream 0.37.17 (anyone holding an API key could read any file as root, including the internal key, the secret key, provider keys and the databases). Upstream asks affected operators to **rotate the secret key (HR_SECRET_KEY), the console password, every provider key and every API key**. The secret key here is `/app/data/.secrets/secret-key`; stored connections and MCP secrets are sealed under it. Rotate MCP server tokens too if untrusted agents ran.
* **Rolling back to 0.1.0 is not clean.** The first start on 0.41.16 moves some stored tokens and MCP secrets into new forms that 0.37.13 cannot read. Keep the backup Cloudron takes before the update.
* The first start after the update reinstalls the agent command-line tools once, now each from a pinned version checked against a committed digest or lock (opencode 1.18.23, Codex and Claude Code from upstream's locks). The console does not answer until that finishes: allow several minutes.
* Downloads at first start now run as unprivileged install users, which are behind the same egress firewall as agent sessions.
* Environment build users moved above the session user range (they could overlap with a session's user before) and are firewalled like sessions.
* Since 0.41 the HarnessRouter runner (root) reaches remote MCP servers for agents. Root is now firewalled from Cloudron's internal network too, so an agent still cannot reach another app's internal address, through the runner or directly. An MCP server must be reachable at a public address or through this Cloudron's HTTPS front door.
* Files under `/app` belong to root and are read-only (upstream's GHSA-mm72-wr37-26pv). The data volume follows upstream's new ownership model.
* The image carries the console's third-party licence texts at `/app/THIRD-PARTY-console.txt`; the LGPL image library is no longer included.
* The package's listing now says it is unofficial and not supported by the HarnessRouter project.

[0.1.0]
* First package of HarnessRouter Community Edition 0.37.13, rebuilt from upstream source on `cloudron/base` 6.0.1.
* Broker mode is forced: agents never hold a real provider key.
* Each agent session runs as its own user behind an IPv4 and IPv6 egress firewall; the app refuses to start if the firewall cannot be installed.
* The console password is generated on first start; the published default is refused.
* Agent session workspaces are kept outside the backup and rebuilt from each session's checkpoint.
* Default memory limit 4 GiB, measured against ten concurrent agent sessions.
