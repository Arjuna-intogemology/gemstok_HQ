import 'package:flutter/material.dart';

/// Sidebar sections, in sidebar order. `group` = the small heading it sits under
/// (null = stands alone: Today at the top, ASK and Settings at the bottom).
/// `icon` = shown in the sidebar and in ⌘K search · `about` = the hover hint · `words` = extra ⌘K search words
/// (things INSIDE the page, so "zoho" finds Renewals). `ready` = built; the others stay grey.
enum HqSection {
  today('Today', Icons.wb_sunny_outlined, 'What needs you now + sign-ups, active people, stones, credits today and this week.',
      words: 'home start dashboard', ready: true),

  // ---- Users: who joins, who comes back, what they do
  joining('Sign-ups', Icons.person_add_alt_1_outlined, 'New members per day / week, by app and by sign-in type (Apple · Google · Email).',
      group: 'Users', words: 'joining joined new members signup register', ready: true),
  using('Active people', Icons.bolt_outlined, 'Who opened each app in the last 24 hours, 7 and 30 days.',
      group: 'Users', words: 'using active opens daily weekly monthly dau mau', ready: true),
  staying('Coming back', Icons.replay_outlined, 'Of the people who joined each week: how many came back in their first week.',
      group: 'Users', words: 'staying retention return churn', ready: true),
  doing('What they do', Icons.insights_outlined, 'Market stones, boosts, credits bought / spent, chats started, Gemmit posts / circles, follows.',
      group: 'Users', words: 'doing activity stones market boosts credits chats gemmit posts follows', ready: true),
  people('Find a person', Icons.person_search_outlined, 'Search by name, username or GSM ID → joined, apps used, last seen, tier, stones.',
      group: 'Users', words: 'people search member gsm username profile lookup', ready: true),

  // ---- Talk: messages in, messages out
  messages('Messages', Icons.campaign_outlined, 'Send as Gemstok Team (GSM-000001) to one app or all apps, everyone or people you pick.',
      group: 'Talk', words: 'broadcast send message notify push team announce', ready: true),
  reports('Reports', Icons.flag_outlined, 'Every report people send from the apps (people, stones, posts) in one place.',
      group: 'Talk', words: 'report abuse flag complaint trader', ready: true),
  restores('Restore requests', Icons.restore_outlined, 'Deleted members who came back: old GSM → new TEMP id, and the line to approve.',
      group: 'Talk', words: 'restore deleted account temp rejoin pin approve', ready: true),
  ideas('Ideas', Icons.lightbulb_outline, 'The idea pool: one credit per idea, "also suggested", New → Planned → Done.',
      group: 'Talk', words: 'idea suggestion feature request credit', ready: true),

  // ---- Grow: getting people in, telling the world, the money it makes
  leads('Leads', Icons.qr_code_2_outlined, 'Your QR links per place or person: clicks, who signed up, approved agents.',
      group: 'Grow', words: 'qr campaign link tag agent referral clicks brought', ready: true),
  downloads('Downloads', Icons.download_outlined, 'iPhone downloads and Android installs, active devices, store reviews.',
      group: 'Grow', words: 'app store google play installs reviews ios android', ready: true),
  websites('Websites', Icons.language_outlined, 'Visitors and page views per site (Cloudflare).',
      group: 'Grow', words: 'cloudflare visits traffic site pages', ready: true),
  blogs('Blogs', Icons.edit_note_outlined, 'Write and publish on the 5 blogs — easy text, pictures, drafts, tabs.',
      group: 'Grow', words: 'blog post write publish picture image tabs category draft intogemology', ready: true),
  money('Money', Icons.payments_outlined, 'Store purchases, App Store proceeds and in-app purchases, AdMob earnings.',
      group: 'Grow', words: 'revenue credits purchases admob ads proceeds earnings', ready: true),

  // ---- Keep running: dates, versions, servers, space
  renewals('Renewals', Icons.event_repeat_outlined, 'Everything that expires: keys, domains, Zoho email logins, NIPO trademarks.',
      group: 'Keep running', words: 'renew expire domain email zoho nipo trademark apple secret key token', ready: true),
  releases('Releases', Icons.rocket_launch_outlined, 'Per app: version on this Mac vs versions in use, and planned updates.',
      group: 'Keep running', words: 'version update build release', ready: true),
  servers('Servers', Icons.dns_outlined, 'Status, edge functions, logs, keep alive, cron jobs, app switches.',
      group: 'Keep running', words: 'supabase functions logs cron keep alive status database', ready: true),
  storage('Storage', Icons.pie_chart_outline, 'Database sizes (500 MB each) and R2 photo storage (10 GB).',
      group: 'Keep running', words: 'space size database r2 photos disk', ready: true),

  ask('ASK', Icons.chat_bubble_outline, 'Save a question; say "answer" in the Claude chat; the answer shows here.',
      words: 'claude question answer', ready: true),
  settings('Settings', Icons.settings_outlined, 'Keys, connections, help (how to use HQ) and recovery.',
      words: 'keys password connection help recovery keychain', ready: true);

  const HqSection(this.label, this.icon, this.about, {this.group, this.words = '', this.ready = false});

  final String label;
  final IconData icon;
  final String about;
  final String? group;
  final String words;
  final bool ready;
}
