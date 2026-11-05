#!/usr/bin/env python3
"""Provision a local account restricted to Bolhuis Studio database names."""

import configparser
import os
from pathlib import Path
import secrets
import subprocess


config_path = Path(os.environ.get('XDG_CONFIG_HOME', Path.home() / '.config')) / 'bolhuis-studio/mysql.cnf'
sudo = ['sudo', '-A'] if os.environ.get('SUDO_ASKPASS') else ['sudo']


def administrator(sql):
    result = subprocess.run(sudo + ['mysql', '--batch', '--skip-column-names'], input=sql,
                            capture_output=True, text=True, check=False)
    if result.returncode:
        raise SystemExit('Local MySQL administration failed. Check sudo access; credentials were not printed.')
    return result.stdout.strip()


if config_path.exists():
    config = configparser.ConfigParser(interpolation=None)
    config.read(config_path)
    client = config['client']
    if client.get('user') != 'bolhuis_studio' or client.get('host') != '127.0.0.1':
        raise SystemExit('Existing MySQL config has unexpected account details; no changes made.')
    result = subprocess.run(['mysql', f'--defaults-extra-file={config_path}', '-e', 'SELECT 1'],
                            capture_output=True, check=False)
    if result.returncode:
        raise SystemExit('Existing Bolhuis Studio credentials do not connect; no password was reset.')
else:
    existing = administrator("SELECT COUNT(*) FROM mysql.user WHERE User = 'bolhuis_studio';")
    if existing != '0':
        raise SystemExit('A MySQL account already exists without a local config; refusing to reset it.')
    password = secrets.token_hex(32)
    config_path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    descriptor = os.open(config_path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(descriptor, 'w') as handle:
        handle.write('[client]\nhost=127.0.0.1\nport=3306\nuser=bolhuis_studio\npassword=' + password + '\n')
    administrator("CREATE USER 'bolhuis_studio'@'127.0.0.1' IDENTIFIED BY '" + password + "';")

administrator("GRANT ALL PRIVILEGES ON `bolhuis\\_studio\\_%`.* TO 'bolhuis_studio'@'127.0.0.1';")
print(f'Bolhuis Studio MySQL account ready. Private credentials: {config_path}')
