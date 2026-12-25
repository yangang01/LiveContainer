#pragma once
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

// Persisted style IDs 1, 3 and 6–8 are retired. Keep the preview and guest in sync.
static inline NSString *LCReturnSymbol(NSInteger style, BOOL rightSide) {
    switch (style) {
        case 2: return @"house.fill";
        case 4: return @"ellipsis";
        case 5: return @"sparkles";
        case 9: return @"heart.fill";
        case 10: return @"bolt.fill";
        case 11: return @"leaf.fill";
        case 12: return @"waveform";
        default: return rightSide ? @"chevron.left" : @"chevron.right";
    }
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
        CGRect inset = CGRectInset(light.bounds, 2.25, 2.25);
        UIBezierPath *track = [UIBezierPath bezierPathWithRoundedRect:inset
                                                       cornerRadius:MIN(inset.size.width, inset.size.height) / 2];
        UIBezierPath *laps = [track copy];
        [laps appendPath:track];
        CAShapeLayer *arc = [CAShapeLayer layer];
        arc.frame = light.bounds;
        arc.path = laps.CGPath;
        arc.fillColor = nil;
        arc.strokeColor = color.CGColor;
        arc.lineWidth = 3.5;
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

static inline void LCSetLightPaused(CALayer *layer, BOOL paused) {
    if (paused == (layer.speed == 0)) return;
    if (paused) {
        CFTimeInterval local = [layer convertTime:CACurrentMediaTime() fromLayer:nil];
        layer.speed = 0;
        layer.timeOffset = local;
    } else {
        CFTimeInterval offset = layer.timeOffset;
        layer.speed = 1;
        layer.timeOffset = 0;
        layer.beginTime = 0;
        layer.beginTime = [layer convertTime:CACurrentMediaTime() fromLayer:nil] - offset;
    }
}

// The container belongs exclusively to the light. Brightness and lifecycle
// changes must not replace a running animation or reset its phase.
static inline void LCUpdateLight(UIView *host, CGSize size, NSInteger mode, NSInteger rgb,
                                 CGFloat speed, CGFloat length, BOOL paused) {
    CALayer *current = host.layer.sublayers.firstObject;
    if (!mode || UIAccessibilityIsReduceMotionEnabled()) {
        [current removeFromSuperlayer];
        return;
    }
    NSString *key = [NSString stringWithFormat:@"%ld:%ld:%g:%g", (long)mode, (long)rgb, speed, length];
    // UIKit may discard animations while a scene is detached.
    CALayer *target = current.sublayers.firstObject;
    BOOL lostMotion = !paused && (![target animationForKey:@"motion"] ||
                                  (mode == 3 && ![target animationForKey:@"tip"]));
    if (lostMotion || ![current.name isEqualToString:key] || !CGSizeEqualToSize(current.bounds.size, size)) {
        [current removeFromSuperlayer];
        UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:(CGRect){CGPointZero, size}
                                                        cornerRadius:MIN(size.width, size.height) / 2];
        current = LCHandleLight(path, size, mode, rgb, 1, speed, length);
        current.name = key;
        [host.layer addSublayer:current];
    }
    LCSetLightPaused(current, paused);
}

static inline CGFloat LCIconPoints(CGSize size, BOOL roundStyle, CGFloat scale, CGFloat multiplier) {
    CGFloat base = MIN(27, MAX(10, (roundStyle ? 19 : 13) * scale));
    return MIN(base * multiplier, MIN(size.width, size.height) * .76);
}

static inline UIColor *LCIconTint(NSInteger rgb) {
    if (rgb < 0) return UIColor.labelColor;
    return [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0 green:((rgb >> 8) & 255) / 255.0
                            blue:(rgb & 255) / 255.0 alpha:1];
}

static inline UIImage *LCDotsGlyph(CGSize size, CGFloat multiplier) {
    CGFloat unit = MIN(size.width / 22.0, size.height / 66.0) * multiplier;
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
