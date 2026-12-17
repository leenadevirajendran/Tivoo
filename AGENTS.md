# Tivoo project rules

## Project layout
- Flutter app: the root folder (Dart code in /lib). Git repo "Tivoo".
- Backend: FastAPI + SQLAlchemy + MySQL in /backend (Python code in /backend/app). Separate Git repo "Tivoo---backend".
- /backend is ignored by the root repo on purpose. Commit app changes from the root and backend changes from inside /backend, as separate commits.
- The backend and its MySQL database both run on the Hostinger VPS (72.62.66.99). Deploys are manual: see /backend/docs/VPS_DEPLOY.md. There is no second server or failover. Email is sent through the Brevo HTTPS API.

## Safety
- Before starting any task, commit the current state in both repos so it can be undone.
- Never print, commit or read .env files or secrets. Use .env.example to learn setting names.
- Make small changes, one feature per task. Explain the plan before editing money, auth or database code.

## Money and state
- The server owns money, scores, gifts and room state. The app never adds coins, points or diamonds locally.
- Every money endpoint takes an idempotencyKey and uses SELECT ... FOR UPDATE on wallets.
- Never trust user IDs from the request body. Use the authenticated user from the token.

## API contract
- Every change to an API field or socket event updates BOTH /backend schemas and the matching Dart models in /lib in the same task.
- Socket event names are snake_case and must match /backend/docs/events.md. If that file does not exist yet, create it from the event names in /backend/app before using any event.

## Database
- Until Alembic is set up, add new tables or columns to the SQLAlchemy models and list the change in the task summary. After Alembic is set up, every change needs a migration. Never edit schema.sql by hand.

## Before saying a task is done
- Run `flutter analyze` in the root folder and fix any new errors.
- Run `pytest` in /backend if a database is available. If tests cannot run, say so clearly instead of claiming they passed.
- List every file changed in both repos.