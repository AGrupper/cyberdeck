export type Note = {
  id: string;
  title: string;
  body: string;
  createdAt: string;
  updatedAt: string;
};

export type NoteInput = { title: string; body: string };

export class NotesStore {
  private notes = new Map<string, Note>();
  private searchCache = new Map<string, Note[]>();
  private nextId = 1;

  list(): Note[] {
    return [...this.notes.values()];
  }

  get(id: string): Note | undefined {
    return this.notes.get(id);
  }

  create(input: NoteInput): Note {
    const now = new Date().toISOString();
    const note: Note = {
      id: String(this.nextId++),
      title: input.title,
      body: input.body,
      createdAt: now,
      updatedAt: now,
    };
    this.notes.set(note.id, note);
    this.searchCache.clear();
    return note;
  }

  update(id: string, input: Partial<NoteInput>): Note | undefined {
    const old = this.notes.get(id);
    if (!old) return undefined;
    const note: Note = {
      ...old,
      ...input,
      updatedAt: new Date().toISOString(),
    };
    this.notes.set(id, note);
    return note;
  }

  delete(id: string): boolean {
    const removed = this.notes.delete(id);
    if (removed) this.searchCache.clear();
    return removed;
  }

  search(query: string): Note[] {
    const key = query.toLowerCase();
    const cached = this.searchCache.get(key);
    if (cached) return cached;
    const found = this.list().filter(
      (n) => n.title.toLowerCase().includes(key) || n.body.toLowerCase().includes(key),
    );
    this.searchCache.set(key, found);
    return found;
  }
}
