// 首页：创建入口和最近报销单。
import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../models/claim.dart';
import '../models/reimbursement_policy.dart';
import '../widgets/app_top_bar.dart';
import '../widgets/claim_card.dart';
import '../widgets/create_cta.dart';
import '../widgets/empty_hint.dart';
import 'detail_page.dart';
import 'editor_page.dart';

class HomePage extends StatelessWidget {
  final List<Claim> claims;
  final ReimbursementPolicy policy;
  final ValueChanged<Claim> onSaveClaim;
  final VoidCallback onSeeAll;

  const HomePage({
    super.key,
    required this.claims,
    required this.policy,
    required this.onSaveClaim,
    required this.onSeeAll,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final recent = claims.take(3).toList();
    return Column(
      children: [
        AppTopBar(title: 'SnapClaim', displayFont: true),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 120),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 24),
                Center(child: CreateCta(onTap: () => _openEditor(context))),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Text(
                      '最近报销单',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: c.fg,
                      ),
                    ),
                    const Spacer(),
                    GestureDetector(
                      onTap: onSeeAll,
                      child: Text(
                        '查看全部',
                        style: TextStyle(fontSize: 12, color: c.fgSoft),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (recent.isEmpty)
                  const EmptyHint(
                    icon: Icons.inbox_outlined,
                    text: '暂无报销单',
                    card: true,
                  )
                else
                  Column(
                    children: [
                      for (final claim in recent) ...[
                        ClaimCard(
                          claim: claim,
                          onTap: () => _openDetail(context, claim),
                          onSaveClaim: onSaveClaim,
                        ),
                        const SizedBox(height: 12),
                      ],
                    ],
                  ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _openEditor(BuildContext context) {
    final now = DateTime.now();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => EditorPage(
          claim: Claim.draft(date: now, policy: policy),
          onSave: onSaveClaim,
        ),
      ),
    );
  }

  void _openDetail(BuildContext context, Claim claim) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DetailPage(claim: claim, onSave: onSaveClaim),
      ),
    );
  }
}
