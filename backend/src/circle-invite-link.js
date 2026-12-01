export function circleInviteUrl(appBaseUrl, inviteCode) {
  return `${new URL(appBaseUrl).origin}/join/${encodeURIComponent(inviteCode)}`;
}
