CREATE TABLE community_comment (
    id TEXT PRIMARY KEY,
    post TEXT NOT NULL REFERENCES community_post(id) ON DELETE CASCADE,
    owner TEXT NOT NULL,
    author TEXT NOT NULL,
    body TEXT NOT NULL,
    created INTEGER NOT NULL,
    state TEXT NOT NULL DEFAULT 'published' CHECK (state IN ('published', 'pending', 'removed')),
    review_revision INTEGER NOT NULL DEFAULT 0,
    reviewed_by TEXT,
    reviewed_at INTEGER
);
--> statement-breakpoint
CREATE INDEX community_comments_by_post ON community_comment(post, created DESC, id DESC);
--> statement-breakpoint
CREATE INDEX community_comments_by_owner ON community_comment(owner);
--> statement-breakpoint
CREATE INDEX community_pending_comments ON community_comment(created, id) WHERE state='pending';
--> statement-breakpoint
CREATE TABLE community_comment_report (
    comment TEXT NOT NULL REFERENCES community_comment(id) ON DELETE CASCADE,
    viewer TEXT NOT NULL,
    created INTEGER NOT NULL,
    reason TEXT NOT NULL,
    resolved INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (comment, viewer)
);
--> statement-breakpoint
CREATE INDEX community_comment_reports_by_viewer ON community_comment_report(viewer);
--> statement-breakpoint
CREATE INDEX community_open_comment_reports ON community_comment_report(comment) WHERE resolved=0;
--> statement-breakpoint
CREATE TRIGGER community_new_comment_report AFTER INSERT ON community_comment_report
BEGIN
    UPDATE community_comment SET review_revision=review_revision+1 WHERE id=NEW.comment;
END;
--> statement-breakpoint
CREATE TRIGGER community_resolve_comment_reports AFTER UPDATE OF reviewed_at ON community_comment
BEGIN
    UPDATE community_comment_report SET resolved=1 WHERE comment=NEW.id AND resolved=0;
END;
