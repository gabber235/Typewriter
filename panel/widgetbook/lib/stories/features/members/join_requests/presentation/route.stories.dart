import "package:typewriter_panel/typewriter_panel.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/stories/features/members/membership_story.dart";

@widgetbook.UseCase(
  name: "Join requests page",
  type: JoinRequestsPage,
  path: "Organization/Joining",
)
Widget joinRequestsPageUseCase(BuildContext context) {
  return membershipStory(
    context,
    page: const JoinRequestsRoute(),
    varied: MembershipList.joinRequests,
  );
}
