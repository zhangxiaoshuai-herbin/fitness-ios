CREATE TABLE fitness_station (
    id TEXT PRIMARY KEY,
    host TEXT NOT NULL,
    control TEXT NOT NULL,
    seen INTEGER NOT NULL,
    ticket TEXT,
    ticket_until INTEGER NOT NULL DEFAULT 0,
    viewer TEXT,
    lease TEXT,
    viewer_until INTEGER NOT NULL DEFAULT 0,
    offer TEXT,
    answer TEXT
);

