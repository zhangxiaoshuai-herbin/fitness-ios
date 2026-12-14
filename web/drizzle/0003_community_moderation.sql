ALTER TABLE community_post ADD COLUMN state TEXT NOT NULL DEFAULT 'published'
    CHECK (state IN ('published', 'pending', 'removed'));
--> statement-breakpoint
ALTER TABLE community_post ADD COLUMN reviewed_by TEXT;
--> statement-breakpoint
ALTER TABLE community_post ADD COLUMN reviewed_at INTEGER;
--> statement-breakpoint
ALTER TABLE community_post ADD COLUMN review_revision INTEGER NOT NULL DEFAULT 0;
--> statement-breakpoint
ALTER TABLE community_report ADD COLUMN reason TEXT NOT NULL DEFAULT '其他';
--> statement-breakpoint
ALTER TABLE community_report ADD COLUMN resolved INTEGER NOT NULL DEFAULT 0;
--> statement-breakpoint
CREATE INDEX community_posts_by_state ON community_post(state, created, id);
--> statement-breakpoint
CREATE INDEX community_open_reports ON community_report(post) WHERE resolved=0;
--> statement-breakpoint
CREATE TRIGGER community_resolve_reports AFTER UPDATE OF reviewed_at ON community_post
BEGIN
    UPDATE community_report SET resolved=1 WHERE post=NEW.id AND resolved=0;
END;
--> statement-breakpoint
CREATE TRIGGER community_new_report AFTER INSERT ON community_report
BEGIN
    UPDATE community_post SET review_revision=review_revision+1 WHERE id=NEW.post;
END;
