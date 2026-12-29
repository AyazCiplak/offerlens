-- Mirrors the roles on Neon (docs/runbook.md, section "Neon"). The container runs this once,
-- as its superuser, before any test connects. The passwords only exist in this container.
CREATE ROLE offerlens_owner LOGIN BYPASSRLS PASSWORD 'owner-test-password';
CREATE ROLE offerlens_app   LOGIN           PASSWORD 'app-test-password';

CREATE DATABASE offerlens OWNER offerlens_owner;

-- Stays unmigrated until MigrationTests runs the migrations on it from scratch.
CREATE DATABASE offerlens_empty OWNER offerlens_owner;
