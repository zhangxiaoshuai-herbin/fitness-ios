CREATE TABLE community_post (
    id TEXT PRIMARY KEY,
    owner TEXT NOT NULL,
    author TEXT NOT NULL,
    topic TEXT NOT NULL,
    title TEXT NOT NULL,
    body TEXT NOT NULL,
    photo BLOB,
    created INTEGER NOT NULL
);
--> statement-breakpoint
CREATE INDEX community_newest ON community_post(created DESC, id DESC);
--> statement-breakpoint
CREATE TABLE community_like (
    post TEXT NOT NULL REFERENCES community_post(id) ON DELETE CASCADE,
    viewer TEXT NOT NULL,
    PRIMARY KEY (post, viewer)
);
--> statement-breakpoint
CREATE TABLE community_report (
    post TEXT NOT NULL REFERENCES community_post(id) ON DELETE CASCADE,
    viewer TEXT NOT NULL,
    created INTEGER NOT NULL,
    PRIMARY KEY (post, viewer)
);
--> statement-breakpoint
CREATE TABLE community_block (
    viewer TEXT NOT NULL,
    author TEXT NOT NULL,
    PRIMARY KEY (viewer, author)
);
