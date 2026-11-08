import 'package:dentist_app/features/patients/widgets/patients_screen_body.dart';
import 'package:dentist_app/features/patients/widgets/patient_search_filter_bar.dart';
import 'package:dentist_app/models/user.dart';
import 'package:dentist_app/providers/user_provider.dart';
import 'package:dentist_app/widgets/list_pagination_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('患者列表底部分页栏移除，顶部页码及统计入口保留', (tester) async {
    final search = TextEditingController();
    final scroll = ScrollController();
    final users = UserProvider(
      currentUser: User(
        id: 1,
        username: 'test',
        email: '',
        password: '',
        role: 'admin',
      ),
    );
    addTearDown(search.dispose);
    addTearDown(scroll.dispose);
    addTearDown(users.dispose);
    var statistics = 0;
    await tester.pumpWidget(
      ChangeNotifierProvider<UserProvider>.value(
        value: users,
        child: MaterialApp(
          home: Scaffold(
            body: PatientsScreenBody(
              isLoading: false,
              patients: const [],
              totalPatientsInDatabase: 120,
              currentPage: 2,
              totalPages: 3,
              searchQuery: '',
              timePreset: PatientTimePreset.all,
              dateFilterType: 'first_visit_date',
              startDate: null,
              endDate: null,
              isDateRangeFiltering: false,
              currentSort: 'updated',
              ascending: false,
              searchController: search,
              scrollController: scroll,
              onSearch: (_) {},
              onClearSearch: () {},
              onApplyTimeFilter:
                  ({
                    required dateFilterType,
                    required preset,
                    start,
                    end,
                  }) async {},
              onClearTimeFilter: () {},
              onClearAllFilters: () {},
              onRefresh: () async {},
              onAddPatient: () {},
              onShowPatientDetail: (_) {},
              onApplySort: (_, __) {},
              onEditPatient: (_) {},
              onDeletePatient: (_) {},
              onShowStatistics: () => statistics++,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ListPaginationBar), findsNothing);
    expect(find.textContaining('第 2/3 页'), findsWidgets);
    await tester.tap(find.byTooltip('患者统计'));
    expect(statistics, 1);
    expect(tester.takeException(), isNull);
  });
}
