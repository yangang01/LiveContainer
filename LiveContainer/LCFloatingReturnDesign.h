#pragma once
#import <UIKit/UIKit.h>

// Both the settings preview and the guest use this edge-anchored outline.
static inline UIBezierPath *LCBeadOutline(CGSize size, BOOL rightSide) {
    CGFloat w = size.width, h = size.height;
    UIBezierPath *path = [UIBezierPath bezierPath];
    [path moveToPoint:CGPointMake(w, 0)];
    [path addCurveToPoint:CGPointMake(0, h * .36)
            controlPoint1:CGPointMake(w, h * .24)
            controlPoint2:CGPointMake(0, h * .14)];
    [path addLineToPoint:CGPointMake(0, h * .64)];
    [path addCurveToPoint:CGPointMake(w, h)
            controlPoint1:CGPointMake(0, h * .86)
            controlPoint2:CGPointMake(w, h * .76)];
    [path closePath];
    if (!rightSide) [path applyTransform:CGAffineTransformMake(-1, 0, 0, 1, w, 0)];
    return path;
}

static inline UIImage *LCHandleGlyph(CGSize size, BOOL bead) {
    CGFloat unit = MIN(size.width / 22.0, size.height / 66.0);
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
