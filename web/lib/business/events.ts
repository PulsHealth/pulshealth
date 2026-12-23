/** What a webhook can report, for the pages that list it. */
export const EVENTS: [string, string][] = [
  ["member.joined", "Accepted an invitation"],
  ["member.first_data", "First upload arrived"],
  ["member.check_access", "A data type went silent"],
  ["member.quiet", "No contact for 3 days"],
  ["member.server_refused", "Your server turned the phone away"],
  ["member.limited", "iPhone shares less history than asked"],
  ["member.recovered", "Data is back"],
  ["member.paused", "Paused"],
  ["member.resumed", "Resumed"],
  ["member.done", "Sent their one copy"],
  ["member.left", "Left"],
  ["member.removed", "Removed by you"],
  ["member.item_off", "Stopped sharing an optional data type"],
  ["member.item_on", "Shares it again"],
  ["member.item_added", "Said yes to sharing more"],
  ["member.survey_answered", "Answered a survey"],
];
