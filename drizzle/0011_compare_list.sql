ALTER TABLE user_settings ADD COLUMN compare TEXT NOT NULL DEFAULT '[]';
--> statement-breakpoint
UPDATE user_settings SET compare = (SELECT json_group_array(resort_id) FROM (SELECT resort_id FROM user_favorites f WHERE f.user_id = user_settings.user_id ORDER BY position LIMIT 30));
