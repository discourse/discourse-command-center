# frozen_string_literal: true

# Seeds the development DB with users for exercising the discourse-command-center
# plugin in the admin UI. Run after `bin/rake db:migrate dev:populate`:
#
#   bin/rails runner plugins/discourse-command-center/script/seed_test_scenarios.rb
#
# Then follow the matching TESTING.md. The script is idempotent — re-run it any
# time to reset the seeded users back to a clean BEFORE state (un-suspended,
# un-silenced, admin revoked) without touching the rest of the dev DB.

raise "Refusing to run outside development" unless Rails.env.development?

PASSWORD = "Testpass1234!"

puts "==> Enabling the command center"
SiteSetting.command_center_enabled = true

def find_or_make_user(username, name)
  User.find_by(username: username) ||
    User.create!(
      username: username,
      name: name,
      email: "#{username}@example.com",
      password: PASSWORD,
      active: true,
      approved: true,
      trust_level: TrustLevel[1]
    )
end

# dev:populate does not seed an admin, so make sure we have one to sign in with.
admin = find_or_make_user("cc_admin", "Command Admin")
admin.update!(admin: true) unless admin.admin?
puts "==> Admin user ready: cc_admin / #{PASSWORD}"

# Targets the scenarios act on.
targets = {
  "cc_bob" => "Bob", # suspend / silence
  "cc_alice" => "Alice", # grant admin
  "cc_john" => "John", # impersonate
  "cc_carol" => "Carol" # neutral / user quick action
}
created = targets.map { |username, name| find_or_make_user(username, name) }

# Two near-identical usernames so the ambiguity flow (multiple matches) can be
# demonstrated by typing "suspend alex ...".
find_or_make_user("alex_one", "Alex One")
find_or_make_user("alex_two", "Alex Two")

puts "==> Resetting targets to a clean BEFORE state"
created.each do |user|
  user.update!(
    suspended_at: nil,
    suspended_till: nil,
    silenced_till: nil,
    admin: false
  )
  UserHistory.where(target_user_id: user.id).delete_all
end

# Remove any categories/groups a previous run created so "create" commands work.
%w[radios].each { |name| Category.where("lower(name) = ?", name).destroy_all }
Group.where(name: %w[site_baddies]).destroy_all

puts <<~MSG
  ==> Done.

  Sign in as cc_admin / #{PASSWORD}, open /admin, press the search shortcut
  (Cmd/Ctrl + /) and follow TESTING.md.

  Targets: #{targets.keys.join(", ")}
  Ambiguous pair: alex_one, alex_two
MSG
