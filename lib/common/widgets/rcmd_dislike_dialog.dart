import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/home/rcmd/result.dart';
import 'package:PiliPlus/models/model_video.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account_type.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// 首页推荐的“不感兴趣 / 减少此类推荐”弹窗。
///
/// App 端推荐项会使用接口返回的 dislikeReasons / feedbacks 走
/// [VideoHttp.feedDislike]；Web 端或没有精细选项时退化为点踩。
Future<void> showRcmdDislikeDialog({
  required BuildContext context,
  required BaseSimpleVideoItemModel videoItem,
  VoidCallback? onRemove,
}) async {
  final account = Accounts.get(AccountType.recommend);
  final accessKey = account.accessKey;
  if (accessKey == null || accessKey.isEmpty) {
    SmartDialog.showToast(
      account.isLogin ? '请退出账号后重新登录，已从当前列表移除' : '账号未登录，已从当前列表移除',
    );
    onRemove?.call();
    return;
  }

  Future<void> submit({
    required String goto,
    required int id,
    int? reasonId,
    int? feedbackId,
    String? toast,
  }) async {
    Get.back();
    SmartDialog.showLoading(msg: '正在提交');
    final res = await VideoHttp.feedDislike(
      goto: goto,
      id: id,
      reasonId: reasonId,
      feedbackId: feedbackId,
    );
    SmartDialog.dismiss();
    if (res.isSuccess) {
      SmartDialog.showToast(toast ?? '已减少此类推荐');
    } else {
      SmartDialog.showToast('提交失败，已从当前列表移除');
    }
    onRemove?.call();
  }

  if (videoItem case final RcmdVideoItemAppModel item) {
    final threePoint = item.threePoint;
    final reasons = threePoint?.dislikeReasons;
    final feedbacks = threePoint?.feedbacks;
    final id = item.param;
    final goto = item.goto;
    if (id != null &&
        goto != null &&
        ((reasons?.isNotEmpty ?? false) || (feedbacks?.isNotEmpty ?? false))) {
      Widget chip(String label, VoidCallback onTap) => ActionChip(
        label: Text(label),
        onPressed: onTap,
      );
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('不想看'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (reasons != null && reasons.isNotEmpty) ...[
                  const Text('减少推荐'),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final reason in reasons)
                        chip(
                          reason.name ?? '未知',
                          () => submit(
                            goto: goto,
                            id: id,
                            reasonId: reason.id,
                            toast: reason.toast,
                          ),
                        ),
                    ],
                  ),
                ],
                if (feedbacks != null && feedbacks.isNotEmpty) ...[
                  if (reasons != null && reasons.isNotEmpty)
                    const SizedBox(height: 14),
                  const Text('反馈'),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final feedback in feedbacks)
                        chip(
                          feedback.name ?? '未知',
                          () => submit(
                            goto: goto,
                            id: id,
                            feedbackId: feedback.id,
                            toast: feedback.toast,
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: Get.back,
              child: const Text('取消'),
            ),
          ],
        ),
      );
      return;
    }
  }

  // Web 端推荐项没有 threePoint，退化为点踩；至少本地移除。
  final bvid = videoItem.bvid;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('不想看'),
      content: const Text('减少此类推荐？'),
      actions: [
        TextButton(
          onPressed: () => Get.back(result: false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Get.back(result: true),
          child: const Text('确定'),
        ),
      ],
    ),
  );
  if (confirmed != true) return;
  if (bvid == null) {
    onRemove?.call();
    return;
  }
  SmartDialog.showLoading(msg: '正在提交');
  final res = await VideoHttp.dislikeVideo(bvid: bvid, type: true);
  SmartDialog.dismiss();
  if (res.isSuccess) {
    SmartDialog.showToast('已减少此类推荐');
  } else {
    SmartDialog.showToast('提交失败，已从当前列表移除');
  }
  onRemove?.call();
}
