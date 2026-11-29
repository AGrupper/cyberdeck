# notes-api

A small HTTP API for notes, in TypeScript on Node's built-in `http` module.
Node 23.6 or later runs the `.ts` files directly.

    npm ci
    cp .env.example .env
    npm start            # PORT defaults to 3000

Routes are in `src/app.ts`. The store is in memmory (`src/store.ts`).
Write routes check a bearer token in `src/auth.ts`. `SPEC.md` is the source of truth.
