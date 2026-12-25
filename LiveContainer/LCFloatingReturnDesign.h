#pragma once
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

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

static inline UIImage *LCDotsGlyph(CGSize size) {
    CGFloat unit = MIN(size.width / 22.0, size.height / 66.0);
    CGSize canvas = CGSizeMake(6 * unit, 24 * unit);
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:canvas];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [UIColor.whiteColor setFill];
        for (int i = 0; i < 3; i++) {
            CGFloat r = (i == 1 ? 2.5 : 1.8) * unit;
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(3*unit-r, (4+8*i)*unit-r, 2*r, 2*r)] fill];
        }
    }];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

NS_ASSUME_NONNULL_END
