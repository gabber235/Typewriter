import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("an organization lines up with the other results", (
    tester,
  ) async {
    await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        const SizedBox(
          width: 360,
          child: Column(
            children: [
              OrganizationSearchResultItem(name: "Acme", logoUrl: ""),
              CreateOrganizationSearchResultItem(),
            ],
          ),
        ),
      ),
    );

    expect(
      tester.getRect(find.text("Acme")).left,
      tester.getRect(find.text("Create Organization")).left,
    );
    expect(
      tester.getSize(find.byType(OrganizationSearchResultItem)),
      tester.getSize(find.byType(CreateOrganizationSearchResultItem)),
    );
  });

  testWidgets("an organization shows that it is being opened", (tester) async {
    final loading = ValueNotifier(false);
    addTearDown(loading.dispose);
    await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        SizedBox(
          width: 360,
          child: ValueListenableBuilder(
            valueListenable: loading,
            builder: (context, value, _) => OrganizationSearchResultItem(
              name: "Acme",
              logoUrl: "",
              loading: value,
            ),
          ),
        ),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);

    // The spinner never settles, so the row turns busy after the panel did.
    loading.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });
}
