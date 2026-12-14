CREATE INDEX community_author_timeline ON community_post(owner, created DESC, id DESC);
