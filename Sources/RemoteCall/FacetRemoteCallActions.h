#import <Foundation/Foundation.h>

#import "remotecall/duo_milestone.h"

NS_ASSUME_NONNULL_BEGIN

BOOL FacetRCActionStatusBarTimeFormat(RCDuoRemoteContext *remote,
                                      NSString *format,
                                      NSError **error);
BOOL FacetRCActionHideIconLabels(RCDuoRemoteContext *remote, NSError **error);
BOOL FacetRCActionDockColumns(RCDuoRemoteContext *remote, int count,
                              NSError **error);
BOOL FacetRCActionUpsideDown(RCDuoRemoteContext *remote, NSError **error);
BOOL FacetRCActionFloatingDock(RCDuoRemoteContext *remote, NSError **error);
BOOL FacetRCActionGridAppSwitcher(RCDuoRemoteContext *remote, NSError **error);
BOOL FacetRCActionDebugOverlay(RCDuoRemoteContext *remote, NSError **error);
BOOL FacetRCActionPerformanceHUD(RCDuoRemoteContext *remote, int mode,
                                 NSError **error);
BOOL FacetRCActionHomeScreenGrid(RCDuoRemoteContext *remote, int columns,
                                 int rows, NSError **error);

NS_ASSUME_NONNULL_END
