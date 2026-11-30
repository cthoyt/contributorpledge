# [The Contributor Pledge](https://contributorpledge.com)

The Contributor Pledge is a public commitment to respect maintainers' time and attention when contributing to Open Source. This is the site where contributors sign it and maintainers check who has signed. It is an initiative of the Software Stewardship Lab, ecosyste.ms and the Open Source Pledge.

Most Open Source projects are maintained by unpaid volunteers, and every pull request adds to their workload. The pledge is a set of short guidelines for contributing with that in mind, such as reading a project's contribution rules and following its LLM policy. The full text is in [`pledges/1.0.0.md`](pledges/1.0.0.md).

Sign in with GitHub, ORCID or an email link, read the pledge and sign it. Signing in with GitHub or ORCID verifies that account, and you can add GitLab, Codeberg and Gitea.com profiles by putting a one-time code in your public profile. You get a signature page to share, and maintainers can look up any profile URL on the site or through the [JSON API](public/openapi.yml) to see which version you signed and when. Maintainers choose whether their project encourages or requires signing. Your email address is used only for signing in, and you can withdraw your signature or delete your account at any time.

## Contributing to the pledge

To suggest a change, edit [the pledge text](pledges/1.0.0.md) on GitHub and open a pull request. Maintainers publish revisions under a new SemVer filename in `pledges/` so existing signatures refer to the original text.

## Local setup

Run `docker compose up -d --build`, then open `http://localhost:3000`. Rebuild after editing the source. Run tests with `docker compose exec app bin/rails test` and load new pledge versions with `docker compose exec app bin/rails db:seed`.

Seeding also updates the stored text of an unsigned version when its file in `pledges/` changes. If the version has signatures seeding stops with an error, and `bin/rails db:seed FORCE=1` overwrites the signed text.

Read your email sign-in link with `docker compose exec app cat tmp/mail/YOUR_EMAIL_ADDRESS`. For GitHub sign-in, set `GITHUB_CLIENT_ID` and `GITHUB_CLIENT_SECRET` in a private `.env` file. Register `http://localhost:3000/auth/github/callback` as the callback and run `docker compose up -d app`. For ORCID sign-in, register a public API client under Developer Tools at `https://sandbox.orcid.org` with the redirect URI `http://localhost:3000/auth/orcid/callback`, then set `ORCID_CLIENT_ID`, `ORCID_CLIENT_SECRET` and `ORCID_HOST=sandbox.orcid.org`.

For native setup, install PostgreSQL and the Ruby in `.ruby-version`, then run `bundle install`, `bin/rails db:prepare` and `bin/rails server`.

## Signature lookup

Look up a profile with `https://contributorpledge.com/api/v1/lookup?profile_url=…`. For response fields, see the [API documentation](https://contributorpledge.com/api) or the [OpenAPI specification](public/openapi.yml).

A forge can reassign a username after verification. If your project requires a signature, compare the contributor's numeric account ID from the forge event with the matching identity's `external_id` on the same host. The API returns the ID as a string.

## GitHub App

The optional GitHub App checks pull request authors against their verified GitHub IDs. Maintainers can find installation and required check instructions at `/github-app`.

Register a public GitHub App, set its webhook URL to `https://APP_HOST/webhooks/github` and enter a webhook secret. Grant repository permissions **Pull requests: Read-only** and **Checks: Read and write**. Leave other permissions at their defaults. Subscribe to **Pull request**, **Check run** and **Check suite**. GitHub sends installation and repository access events automatically.

Set `GITHUB_APP_ID`, `GITHUB_APP_SLUG` (the name in the app's installation URL), `GITHUB_APP_PRIVATE_KEY` (the generated RSA private key in PEM format) and `GITHUB_APP_WEBHOOK_SECRET`. Keep the existing OAuth credentials for contributor sign-in.

## Dokku

Link PostgreSQL, enable HTTPS and set `APP_HOST` to the public hostname. Use `bin/rails secret` to generate `SECRET_KEY_BASE`.

Set `MAIL_FROM` and `SMTP_ADDRESS` for email delivery over STARTTLS. Port 587 is the default. Configure `SMTP_PORT`, `SMTP_USERNAME` and `SMTP_PASSWORD` as needed.

For GitHub sign-in, set `GITHUB_CLIENT_ID` and `GITHUB_CLIENT_SECRET` and register `https://APP_HOST/auth/github/callback` as the callback. For ORCID sign-in, register a public API client under Developer Tools at `https://orcid.org` with the redirect URI `https://APP_HOST/auth/orcid/callback` and set `ORCID_CLIENT_ID` and `ORCID_CLIENT_SECRET`. To accept profiles from other forge instances, set `FORGE_HOSTS`, for example `git.example.org=forgejo,lab.example.org=gitlab`. The software can be `github`, `gitlab`, `forgejo` or `gitea`. Push to the Dokku remote to build the app, run migrations and load the pledge.

## License

The [MIT license](LICENSE) covers the Rails app. The pledge and original design use Apache-2.0. Asset licenses are listed in [REUSE.toml](REUSE.toml).
