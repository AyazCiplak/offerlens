# Runbook: accounts set up by hand

What exists in each external service, the settings that matter, and how to recreate it. Everything else is created by Terraform or the pipeline ([CI/CD and infrastructure](v0/design.md#cicd-and-infrastructure)). The reasons for choosing each service are in the [design document](v0/design.md).

**Credentials and account details** (passwords, connection strings, client IDs and secrets, tenant domain, logins) are in the password manager, never in this repo. `<angle brackets>` mark values to take from there.

**Date to remember:** the Google Cloud Free Trial ends on **2027-03-26**. Upgrade the billing account before then, or the project's resources stop ([Billing](#billing)).

| Service | Exists (2026-12-25) | Not created yet |
|---|---|---|
| [Google Cloud](#google-cloud) | Project, billing, two budgets, OAuth client for Auth0 | Everything Terraform manages (SCRUM-35) |
| [Neon](#neon) | Staging and production projects, database, two roles each | Tables and grants (the migrations first run there in SCRUM-37) |
| [Auth0](#auth0) | One tenant, two connections, a test user | Web app and API registrations per environment (SCRUM-38) |
| [Backblaze B2](#backblaze-b2) | Account | Buckets and keys (SCRUM-35) |

## Google Cloud

### Project
- Name `offerlens`, ID `offerlens-1`, no organization. Terraform needs the ID.

**Recreate:** in the console, create a project named `offerlens`. Project IDs are unique across Google Cloud and can't be reused, so a new project gets a new ID: update it here and in Terraform.

### Billing
- The project is linked to a **Free Trial** billing account. Nothing can be charged during the trial.
- An account that isn't upgraded closes when the trial ends or the credit runs out, and its resources stop. After an upgrade, unused credit lasts until the trial's original end and the always-free tier continues.

**Recreate:** Billing → link the project to the billing account. If several are listed, check that you pick the intended one: the budgets below only watch the account they were created on.

**Upgrade (before 2027-03-26):** Billing → upgrade the account to paid, then check that both budgets are still in place.

### Budgets
Created by hand on the same billing account; Terraform doesn't manage them.

| Budget | Settings | Why |
|---|---|---|
| `offerlens-alerts-only-1-dollar` | 1 a month; all projects and services; free-trial credit **excluded**; alerts at 50 / 90 / 100 % of actual spend | Shows real spend early. It only alerts. If the trial credit were included, it would hide spend. |
| `offerlens-cloud-run-spend-cap-40` | **Spend cap** of 40 a month; Cloud Run in `offerlens-1` only; alerts at 50 / 80 / 100 % | Pauses Cloud Run until the next month when the cap is reached. |

Amounts are in the billing account's currency. The spend cap:
- counts gross list-price cost, before free-tier savings and credits, so a low cap could pause the apps while the real bill is 0. Don't lower it without checking the gross cost first;
- covers all four Cloud Run services together, so runaway staging usage would also pause production;
- isn't instant: usage can go slightly over before it takes effect.

**Recreate:** Billing → Budgets & alerts → create each budget with the settings above. For the second, follow [Google's spend cap guide](https://docs.cloud.google.com/billing/docs/how-to/budgets-spend-caps).

### Google sign-in (OAuth client)
Auth0's built-in Google keys are for testing only, so Auth0 uses our own OAuth client.
- **Consent screen:** External, publishing status Testing, basic scopes only (`openid`, `email`, `profile`).
- **Testing status is not an access control:** apps with only basic scopes are exempt from the test-user list, so any Google account can sign in, possibly after a warning.
- **One web client** for both environments, because they share one Auth0 tenant.

**Recreate** (needs the Auth0 tenant first):
1. In project `offerlens-1`, configure the OAuth consent screen as above.
2. Create an OAuth client of type *Web application* with the redirect URI `https://<tenant domain>/login/callback`.
3. Save the client ID and secret in the password manager, then add them to Auth0 ([Google connection](#auth0)).

## Neon
Two projects on the Free plan, set up the same way: `offerlens-staging` and `offerlens-prod`.
- **Region** AWS `us-west-2`, **Postgres 18**.
- **Database** `offerlens`, owned by `offerlens_owner`. The default `neondb` is unused.

| Role | Created | Used by | Connection |
|---|---|---|---|
| `offerlens_owner` | On the console's Roles page | Flyway migrations | Direct |
| `offerlens_app` | **With SQL only** | The API | Pooled (the host contains `-pooler`) |

**Why SQL only for `offerlens_app`:** roles created in the console, API or CLI join `neon_superuser`, which includes `BYPASSRLS`. The API would then silently skip row-level security ([Tenant isolation](v0/design.md#tenant-isolation)).

### Recreate
Do this once per project:

1. Create the project with the region and Postgres version above.
2. On the Roles page, create `offerlens_owner`. Save its password.
3. Create the database `offerlens` with owner `offerlens_owner`.
4. Connect with `psql` as the owner, using the direct host. Leave the password out of the command; `psql` asks for it.

   ```bash
   psql "postgresql://offerlens_owner@<direct host>/offerlens?sslmode=require"
   ```

5. Create the app role. It can't log in yet, and this password is thrown away in the next step:

   ```sql
   CREATE ROLE offerlens_app NOLOGIN PASSWORD '<throwaway password>';
   ```

6. On the Roles page, reset the password of `offerlens_app`. Save the generated one.
7. Back in `psql`, allow it to log in:

   ```sql
   ALTER ROLE offerlens_app LOGIN;
   ```

8. Build the app's connection string from the owner's **pooled** one by swapping the role and password. `offerlens_app` isn't listed in Neon's Connect dialog.
9. Run the [checks](#check-the-roles).

**Why the throwaway password:** Neon keeps passwords written in SQL in `pg_stat_statements` and, if you use it, the SQL Editor's history. Neon generates the real one in step 6, so it never appears in SQL ([Neon's guide](https://neon.com/docs/manage/roles#create-a-restricted-role-without-exposing-its-password)). The throwaway one must still be strong (12+ mixed characters), or Neon rejects it. `psql`'s `\password` doesn't work on Neon.

**Why connect as the owner:** only the role that created `offerlens_app` can change it with SQL later.

The role has no table access at this point. Its grants come with the migrations.

### Check the roles
As the owner:

```sql
SELECT rolname, rolcanlogin, rolbypassrls,
       pg_has_role(rolname, 'neon_superuser', 'member') AS in_neon_superuser
FROM pg_roles
WHERE rolname IN ('offerlens_owner', 'offerlens_app');
```

`offerlens_app` must show `rolcanlogin` true and the other two **false**. `offerlens_owner` shows true for all three, which is why tests of row-level security must never connect as the owner.

As `offerlens_app`, on the pooled host, this must fail with `permission denied for schema public`:

```sql
CREATE TABLE should_fail (id int);
```

### Change a password
Reset it on the project's Roles page, save the new one, and update every place that uses it.

## Auth0
**One tenant** on the Free plan (which includes only one), region US, shared by staging and production. The environments are separated by application and API audience ([Auth and email](v0/design.md#auth-and-email)); connections, users and Actions are shared.

- **Database connection** (email + password): the default `Username-Password-Authentication`.
- **Google connection:** `google-oauth2`, with our own [OAuth client](#google-sign-in-oauth-client).
- **Test user:** a fictional person in the database connection, for the staging smoke test. Users are shared, so it can sign in to production too. Its email still has to be marked as verified (SCRUM-38).

### Recreate
1. Create a tenant in the US region. Save its domain.
2. Check that the database connection exists.
3. Create the [Google OAuth client](#google-sign-in-oauth-client) with this tenant's domain.
4. Put its client ID and secret in the `google-oauth2` connection, replacing Auth0's built-in keys, and run **Try Connection**.
5. Create the test user in the database connection, with a fictional name and address. Save its login.

A new tenant gives email + password users new `sub` values, so they would no longer match their `users.auth_subject` rows.

## Backblaze B2
Object storage for resume files and backups ([File storage](v0/design.md#file-storage)).
- **Region** US West. It's fixed when the account is created.
- **No payment method.** This is the cost guardrail: without a card every daily cap is fixed at $0 and can't be raised, so usage stops at the free allowance: 10 GB stored, 1 GB of downloads a day and 2,500 Class B calls a day. **Don't add a card** without setting the caps first.

### Recreate
1. Sign up for B2, choosing the **US West** region. Don't add a payment method.
2. On the Caps & Alerts page, check that the caps are $0.
3. Save the login.
