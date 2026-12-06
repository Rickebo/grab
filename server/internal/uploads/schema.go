package uploads

import "database/sql"

func createSchema(db *sql.DB) error {
	tx, err := db.Begin()
	if err != nil {
		return err
	}
	defer tx.Rollback()
	var version int
	if err := tx.QueryRow("PRAGMA user_version").Scan(&version); err != nil {
		return err
	}
	if version == 0 {
		_, err := tx.Exec(`
		CREATE TABLE IF NOT EXISTS uploads (
			id TEXT PRIMARY KEY NOT NULL,
			name TEXT NOT NULL,
			content_type TEXT NOT NULL,
			expires_at INTEGER NOT NULL
		);
		CREATE INDEX IF NOT EXISTS uploads_expiry ON uploads (expires_at, id);
		CREATE TABLE IF NOT EXISTS oidc_logins (
			state TEXT PRIMARY KEY NOT NULL,
			port INTEGER NOT NULL,
			client_state TEXT NOT NULL,
			challenge TEXT NOT NULL,
			nonce TEXT NOT NULL,
			verifier TEXT NOT NULL,
			expires_at INTEGER NOT NULL
		);
		CREATE TABLE IF NOT EXISTS oidc_grants (
			digest TEXT PRIMARY KEY NOT NULL,
			challenge TEXT NOT NULL,
			expires_at INTEGER NOT NULL
		);
		CREATE TABLE IF NOT EXISTS oidc_sessions (
			digest TEXT PRIMARY KEY NOT NULL,
			expires_at INTEGER NOT NULL
		);
		CREATE INDEX IF NOT EXISTS oidc_logins_expiry ON oidc_logins (expires_at);
		CREATE INDEX IF NOT EXISTS oidc_grants_expiry ON oidc_grants (expires_at);
		CREATE INDEX IF NOT EXISTS oidc_sessions_expiry ON oidc_sessions (expires_at);
		ALTER TABLE uploads ADD COLUMN owner TEXT NOT NULL DEFAULT '';
		ALTER TABLE oidc_grants ADD COLUMN owner TEXT NOT NULL DEFAULT '';
		ALTER TABLE oidc_sessions ADD COLUMN owner TEXT NOT NULL DEFAULT '';
		PRAGMA user_version = 1;`)
		if err != nil {
			return err
		}
	}
	return tx.Commit()
}
