# Notes API: spec

## Requirements

1. `GET /health` returns `{"ok": true}`.
2. `POST /notes` creates a note from `{"title", "body"}` and returns it with status 201.
3. `GET /notes` lists every note. `GET /notes/:id` returns one note, or 404.
4. `PUT /notes/:id` updates a note's title or body. `DELETE /notes/:id` removes it and returns 204.
5. `POST`, `PUT` and `DELETE` need `Authorization: Bearer <NOTES_TOKEN>`. Without it they return 401.
6. A title is 1 to 120 characters. A longer title is rejected with 400 and an error message.
7. `GET /notes/search?q=` returns every note whose title or body contains `q`, ignoring case.
   Results always reflect the latest creates, updates and deletes.
8. Invalid JSON in a request body returns 400.

## Non-goals

- Persistence. Notes live in memory and are lost on restart.
- Users or per-user notes. One shared token guards all writes.
