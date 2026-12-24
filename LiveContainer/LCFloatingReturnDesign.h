#pragma once
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

// Resting outline only, adapted from the floating menu's handle geometry.
// Keep flares inside the configured height so the touch target stays predictable.
typedef struct {
    CGFloat width, height, corner, curve, extensionRatio, base, softness;
} LCBeadGeometry;

static inline CGSize LCBeadSize(LCBeadGeometry g, CGFloat scale) {
    return CGSizeMake(round((g.width + g.base) * scale), round(g.height * scale));
}

static inline UIBezierPath *LCBeadOutline(CGSize size, BOOL rightSide, LCBeadGeometry g) {
    CGFloat w = size.width, h = size.height;
    CGFloat reach = w * g.width / (g.width + g.base);
    CGFloat rx = reach * g.corner * .5;
    CGFloat depth = MIN(w - rx, (w - reach + .586 * reach) * g.curve);
    CGFloat normalTail = MIN(h * .24, w - reach + .675 * reach);
    CGFloat tail = g.extensionRatio <= 1 ? normalTail * g.extensionRatio
        : normalTail + (h * .34 - normalTail) * (g.extensionRatio - 1) / 1.5;
    CGFloat ry = MIN(rx * .525 / .413, h * .5 - tail);
    CGFloat bend = .725 + (g.softness - 1) * .38;
    // Preserve curvature control when the flare already fills the available width.
    CGFloat shoulder = bend * (.66 + .34 / g.curve);
    CGFloat x = w - depth;
    UIBezierPath *path = [UIBezierPath bezierPath];
    [path moveToPoint:CGPointMake(w, 0)];
    [path addCurveToPoint:CGPointMake(x, tail)
            controlPoint1:CGPointMake(w, tail * bend)
            controlPoint2:CGPointMake(x + depth * MIN(.98, shoulder), tail)];
    [path addLineToPoint:CGPointMake(rx, tail)];
    [path addCurveToPoint:CGPointMake(0, tail + ry)
            controlPoint1:CGPointMake(rx * .425, tail)
            controlPoint2:CGPointMake(0, tail + ry * .425)];
    [path addLineToPoint:CGPointMake(0, h - tail - ry)];
    [path addCurveToPoint:CGPointMake(rx, h - tail)
            controlPoint1:CGPointMake(0, h - tail - ry * .425)
            controlPoint2:CGPointMake(rx * .425, h - tail)];
    [path addLineToPoint:CGPointMake(x, h - tail)];
    [path addCurveToPoint:CGPointMake(w, h)
            controlPoint1:CGPointMake(x + depth * MIN(.98, shoulder), h - tail)
            controlPoint2:CGPointMake(w, h - tail * bend)];
    [path closePath];
    if (!rightSide) [path applyTransform:CGAffineTransformMake(-1, 0, 0, 1, w, 0)];
    return path;
}

// Shared, noninteractive Core Animation decoration for the host and guest.
static inline CALayer *LCHandleLight(UIBezierPath *outline, CGSize size, NSInteger mode,
                                     NSInteger rgb, CGFloat intensity, CGFloat speed, CGFloat length) {
    CALayer *light = [CALayer layer];
    light.frame = (CGRect){CGPointZero, size};
    light.masksToBounds = YES;
    if (mode == 0 || UIAccessibilityIsReduceMotionEnabled()) return light;
    UIColor *color = [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0
                                     green:((rgb >> 8) & 255) / 255.0
                                      blue:(rgb & 255) / 255.0 alpha:1];
    CAShapeLayer *clip = [CAShapeLayer layer];
    clip.frame = light.bounds;
    clip.path = outline.CGPath;
    light.mask = clip;
    light.opacity = intensity;
    CALayer *target;
    CABasicAnimation *motion;
    if (mode == 3) {
        // Two laps in one path let the luminous arc wrap without a gap.
        UIBezierPath *laps = [outline copy];
        [laps appendPath:outline];
        CAShapeLayer *arc = [CAShapeLayer layer];
        arc.path = laps.CGPath;
        arc.fillColor = nil;
        arc.strokeColor = color.CGColor;
        arc.lineWidth = 4;
        arc.lineCap = kCALineCapRound;
        arc.strokeEnd = .13;
        CABasicAnimation *end = [CABasicAnimation animationWithKeyPath:@"strokeEnd"];
        end.fromValue = @.13;
        end.toValue = @.63;
        end.duration = 3.2 / speed;
        end.repeatCount = HUGE_VALF;
        [arc addAnimation:end forKey:@"tip"];
        motion = [CABasicAnimation animationWithKeyPath:@"strokeStart"];
        motion.fromValue = @0;
        motion.toValue = @.5;
        motion.duration = end.duration;
        target = arc;
    } else {
        CAGradientLayer *glow = [CAGradientLayer layer];
        UIColor *clear = [color colorWithAlphaComponent:0];
        glow.colors = @[(id)clear.CGColor, (id)color.CGColor, (id)clear.CGColor];
        CGFloat height = MIN(size.height * 2, length);
        glow.bounds = CGRectMake(0, 0, size.width, height);
        glow.position = CGPointMake(size.width * .5, size.height * .5);
        if (mode == 1) {
            motion = [CABasicAnimation animationWithKeyPath:@"opacity"];
            motion.fromValue = @.12;
            motion.toValue = @1;
            motion.autoreverses = YES;
            motion.duration = 1.8 / speed;
        } else {
            motion = [CABasicAnimation animationWithKeyPath:@"position.y"];
            motion.fromValue = @(size.height + height * .5);
            motion.toValue = @(-height * .5);
            motion.duration = 2.6 / speed;
        }
        motion.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        target = glow;
    }
    motion.repeatCount = HUGE_VALF;
    [target addAnimation:motion forKey:@"motion"];
    [light addSublayer:target];
    return light;
}

static inline UIImage *LCHandleGlyph(CGSize size, BOOL bead) {
    CGFloat unit = MIN(size.width / 22.0, size.height / (bead ? 80.0 : 66.0));
    CGSize canvas = CGSizeMake(6 * unit, 24 * unit);
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:canvas];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [UIColor.whiteColor setFill];
        if (bead) {
            [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(1.5*unit, unit, 3*unit, 22*unit)
                                        cornerRadius:1.5*unit] fill];
        } else {
            for (int i = 0; i < 3; i++) {
                CGFloat r = (i == 1 ? 2.5 : 1.8) * unit;
                [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(3*unit-r, (4+8*i)*unit-r, 2*r, 2*r)] fill];
            }
        }
    }];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

NS_ASSUME_NONNULL_END
