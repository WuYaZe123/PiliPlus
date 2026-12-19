import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/image_type.dart';
import 'package:PiliPlus/pages/dynamics/widgets/dynamic_panel.dart';
import 'package:PiliPlus/pages/dynamics_summary/controller.dart';
import 'package:PiliPlus/pages/dynamics_summary/models/summary_data.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class DynamicsSummaryPage extends StatelessWidget {
  const DynamicsSummaryPage({super.key});

  static const _presetDays = [1, 3, 7, 30];

  @override
  Widget build(BuildContext context) {
    final controller = Get.putOrFind(DynamicsSummaryController.new);
    return Scaffold(
      appBar: AppBar(title: const Text('更新汇总')),
      body: Column(
        children: [
          Obx(() => _buildRangeSelector(context, controller)),
          Expanded(
            child: Obx(
              () => _buildBody(controller.loadingState.value, controller),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRangeSelector(
    BuildContext context,
    DynamicsSummaryController controller,
  ) {
    final selectedDays = controller.selectedDays.value;
    final range = controller.range;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        spacing: 8,
        children: [
          for (final days in _presetDays)
            ChoiceChip(
              label: Text(switch (days) {
                1 => '今天',
                _ => '近$days天',
              }),
              selected: selectedDays == days,
              onSelected: (selected) {
                if (selected) controller.selectPreset(days);
              },
            ),
          ChoiceChip(
            label: Text(
              selectedDays == 0
                  ? '${_formatDate(range.start)} 至 ${_formatDate(range.end)}'
                  : '自定义',
            ),
            selected: selectedDays == 0,
            onSelected: (_) => _selectCustomRange(context, controller),
          ),
        ],
      ),
    );
  }

  Future<void> _selectCustomRange(
    BuildContext context,
    DynamicsSummaryController controller,
  ) async {
    final currentRange = controller.range;
    final localNow = controller.now.toLocal();
    final today = DateTime(localNow.year, localNow.month, localNow.day);
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2009, 6, 26),
      lastDate: DateTime(today.year, today.month, today.day, 23, 59, 59, 999),
      initialDateRange: DateTimeRange(
        start: currentRange.start,
        end: currentRange.end,
      ),
    );
    if (picked != null && context.mounted) {
      await controller.selectCustom(picked);
    }
  }

  static String _formatDate(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }

  Widget _buildBody(
    LoadingState<DynamicsUpdateSummary> state,
    DynamicsSummaryController controller,
  ) {
    return switch (state) {
      Loading() => const Center(child: CircularProgressIndicator()),
      Error(:final errMsg) => _buildScrollableStatus(
        HttpError(
          isSliver: false,
          errMsg: errMsg,
          onReload: controller.load,
        ),
        controller,
      ),
      Success(:final response) when response.groups.isEmpty =>
        _buildScrollableStatus(
          HttpError(
            isSliver: false,
            errMsg: '该时间范围内没有更新',
            onReload: controller.load,
          ),
          controller,
        ),
      Success(:final response) => _buildSummary(response, controller),
    };
  }

  Widget _buildScrollableStatus(
    Widget child,
    DynamicsSummaryController controller,
  ) {
    final showIncomplete = controller.incomplete.value;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                child,
                if (showIncomplete) _buildIncompleteWarning(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSummary(
    DynamicsUpdateSummary summary,
    DynamicsSummaryController controller,
  ) {
    final showIncomplete = controller.incomplete.value;
    return ListView.builder(
      itemCount: summary.groups.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Text(
                  '${summary.groups.length}位UP主，${summary.updateCount}条更新',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (showIncomplete) _buildIncompleteWarning(context),
            ],
          );
        }
        return _buildGroupCard(
          summary.groups[index - 1],
          controller,
        );
      },
    );
  }

  Widget _buildGroupCard(
    UpSummaryGroup group,
    DynamicsSummaryController controller,
  ) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        key: PageStorageKey('summary-up-${group.mid}'),
        initiallyExpanded: controller.expandedMids.contains(group.mid),
        onExpansionChanged: (_) => controller.toggleGroup(group.mid),
        leading: NetworkImgLayer(
          src: group.face,
          width: 40,
          height: 40,
          type: ImageType.avatar,
        ),
        title: Text(
          group.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          '${group.items.length}条更新 · 最近 ${DateFormatUtils.dateFormat(group.latestPubTs)}',
        ),
        children: [
          for (var index = 0; index < group.items.length; index++)
            DynamicPanel(
              item: group.items[index],
              onRemove: (dynamicId) =>
                  controller.onRemove(group.mid, index, dynamicId),
              onBlock: () => controller.onBlock(group.mid, index),
              onUnfold: () => controller.onUnfold(group.mid, index),
            ),
        ],
      ),
    );
  }

  Widget _buildIncompleteWarning(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          Icon(Icons.warning_amber_rounded, size: 18, color: colorScheme.error),
          Flexible(
            child: Text(
              '汇总可能不完整，请重试',
              style: TextStyle(color: colorScheme.error),
            ),
          ),
        ],
      ),
    );
  }
}
