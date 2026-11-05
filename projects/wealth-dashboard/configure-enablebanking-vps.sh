#!/usr/bin/env bash
# Run on the VPS after registering the application with its public certificate.
set -euo pipefail
application_id="${1:?Supply the Enable Banking application ID}"
[[ "$application_id" =~ ^[a-f0-9-]{36}$ ]] || exit 1
temporary=/rails/storage/enablebanking-setup-private.pem
wealth-compose cp /etc/wealth-dashboard/enablebanking-private.pem "web:$temporary"
wealth-compose exec -T --user root web chown rails:rails "$temporary"
wealth-compose exec -T -e "ENABLE_BANKING_SETUP_APP_ID=$application_id" web bin/rails runner - <<'RUBY'
begin
  abort "Expected exactly one owner" unless User.count == 1
  abort "Encryption must be configured" unless EnableBankingItem.encryption_ready?
  family = User.first.family
  item = family.enable_banking_items.find_or_initialize_by(application_id: ENV.fetch("ENABLE_BANKING_SETUP_APP_ID"))
  abort "Existing authorized connection preserved" if item.session_valid?
  item.assign_attributes(name: "ING", country_code: "NL", psu_type: "personal",
    client_certificate: File.read("/rails/storage/enablebanking-setup-private.pem"))
  item.save!
  puts "ING configuration stored encrypted; bank authorization is still required."
ensure
  path = "/rails/storage/enablebanking-setup-private.pem"
  File.delete(path) if File.file?(path)
end
RUBY
