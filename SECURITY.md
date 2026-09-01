# Security

This repository must not contain application environment files, database
credentials, API tokens, private keys, database dumps, or T3 state databases.

Project scripts read secrets from machine-local files outside this repository.
For example, Recrateam reads MySQL credentials from
`~/.config/recrateam/mysql.cnf`.

If a secret is committed accidentally, revoke it before removing it from Git
history.
