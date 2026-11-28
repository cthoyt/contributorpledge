# The Contributor Pledge

Contributors sign a shared pledge to respect open source maintainers’ time and attention. Anyone can look up a signature by forge profile and see which version the contributor signed and when.

Email addresses stay private. Withdrawing a signature removes it from public lookup. Your sign-in methods, linked profiles and signing history stay in your account until you delete it.

## Contributing to the pledge

Edit [the pledge text](pledges/1.0.0.md) on GitHub and open a pull request. Before merging, a maintainer puts the revision in a new SemVer-named file under `pledges/` and keeps the published edition intact.

## Local setup

Start Rails and PostgreSQL, then open `http://localhost:3000`.

```sh
docker compose up -d --build
```

Run tests with `docker compose exec app bin/rails test`. Rebuild after source changes. To load a new pledge version, run `docker compose exec app bin/rails db:seed`.

For email sign-in, read your link with `docker compose exec app cat tmp/mail/YOUR_EMAIL_ADDRESS`. For GitHub sign-in, set `GITHUB_CLIENT_ID` and `GITHUB_CLIENT_SECRET` in a private `.env`, register `http://localhost:3000/auth/github/callback`, and restart the app with `docker compose up -d app`.

For native setup, install PostgreSQL and the Ruby in `.ruby-version`, then run `bundle install`, `bin/rails db:prepare` and `bin/rails server -p 3000`.

## Signature lookup

The API reference is at `/api`. The JSON lookup accepts a forge profile URL at `/api/v1/lookup?profile_url=…`. See the [OpenAPI specification](public/openapi.yml).

Lookups use the last verified username, which a forge may reassign. If signing is required, compare the contributor’s numeric ID from the forge event with the matching identity’s `external_id` on the same host. The API returns the ID as a string.

GitHub.com uses OAuth. GitLab, Codeberg and Gitea.com use profile challenges. Add trusted instances with `FORGE_HOSTS`, for example `git.example.org=forgejo,lab.example.org=gitlab`.

## Dokku

Link PostgreSQL and enable HTTPS. Set `APP_HOST`, `SECRET_KEY_BASE` (from `bin/rails secret`), `MAIL_FROM` and `SMTP_ADDRESS`. SMTP uses STARTTLS on port 587 by default. Set `SMTP_PORT`, `SMTP_USERNAME` and `SMTP_PASSWORD` as needed. Push to the Dokku remote to build, migrate and seed the app.

## License

The Rails app uses the [MIT license](LICENSE). The pledge and original design use Apache-2.0. See [REUSE.toml](REUSE.toml) for asset licenses.
