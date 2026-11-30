# Features the driver checks

Source of truth: `SPEC.md`. Every write uses `Authorization: Bearer $NOTES_TOKEN` (the driver sets `verify-token`).

| Feature | How to drive it | Proof | Bad input → expected |
|---|---|---|---|
| health | `GET /health` | 200 and body exactly `{"ok":true}` | `GET /nope` → 404 |
| create | `POST /notes` `{"title":"First","body":"hello"}` | 201, body has `title`/`body` as sent and an `id`; `GET /notes/<id>` returns the same title/body; `GET /notes` contains that id | invalid JSON `{bad` → 400 |
| auth | `POST`, `PUT`, `DELETE` with no `Authorization` and with a wrong token | all → 401, and `GET /notes` count is unchanged (nothing was written) | — (the bad inputs are the feature) |
| title-limit | `POST` with a 120-char title, then with a 121-char title | 120 → 201; 121 → 400 with a non-empty `error` string, and the note count only grows by one | empty title → 400 |
| update | `PUT /notes/<id>` `{"title":"Renamed"}` | 200, title `Renamed`, body unchanged; `GET /notes/<id>` returns the same | unknown id `PUT /notes/999999` → 404 |
| search | create `Apple pie`; `search?q=APPLE` → finds it; `PUT` it to `Banana bread`; `search?q=apple` → not found, `search?q=banana` → found; `DELETE` it; `search?q=banana` → not found | ids in each result list exactly as stated (case-insensitive, never stale) | `search?q=` → 400 |
| delete | `DELETE /notes/<id>` | 204, then `GET /notes/<id>` → 404, and the id is gone from `GET /notes` | delete the same id again → 404 |
