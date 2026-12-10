import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:billberrylite/util/color.dart';
import 'package:billberrylite/util/common/app_responsive.dart';

/// Title block for a setup-wizard step.
///
/// The wizard's own bar already shows "Step N of M", so a step only needs a
/// short title and one line of context: a small tinted icon, not a large
/// gradient tile with a 22–30 px heading. One widget so every step matches.
class WizardStepHeader extends StatelessWidget {
  const WizardStepHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: GoogleFonts.poppins(
            fontSize: AppResponsive.subheadingFontSize(context),
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        if (subtitle != null)
          Text(
            subtitle!,
            style: GoogleFonts.poppins(
              fontSize: AppResponsive.smallFontSize(context),
              color: AppColors.textSecondary,
              height: 1.35,
            ),
          ),
      ],
    );

    if (icon == null) return text;

    return Row(
      children: [
        Container(
          padding: EdgeInsets.all(AppResponsive.smallSpacing(context)),
          decoration: BoxDecoration(
            color: AppColors.primary.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(
            icon,
            color: AppColors.primary,
            size: AppResponsive.iconSize(context),
          ),
        ),
        SizedBox(width: AppResponsive.mediumSpacing(context)),
        Expanded(child: text),
      ],
    );
  }
}
