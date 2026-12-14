CREATE INDEX community_likes_by_viewer ON community_like(viewer);
--> statement-breakpoint
CREATE INDEX community_reports_by_viewer ON community_report(viewer);
--> statement-breakpoint
CREATE INDEX community_review_by_moderator ON community_post(reviewed_by) WHERE reviewed_by IS NOT NULL;
