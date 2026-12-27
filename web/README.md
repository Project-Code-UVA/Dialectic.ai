# Web app

The Next.js frontend. Set up the project with the root `README.md` first, then run `dev start`
from anywhere in the repo to start the web app and the API.

| Command, from `web/`   | What it does                          |
| ---------------------- | ------------------------------------- |
| `npm run dev`          | Starts only the web app, on port 3000 |
| `npm test`             | Runs the tests in `__tests__/`        |
| `npm run lint`         | Finds likely mistakes                 |
| `npm run typecheck`    | Checks the types                      |
| `npm run format`       | Formats the code                      |
| `npm run build`        | Builds what Vercel deploys            |

`dev check` runs what CI runs. Hosting: "Frontend hosting" in `docs/architecture.md`.
