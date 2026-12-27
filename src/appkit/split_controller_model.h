#ifndef MW_SPLIT_CONTROLLER_MODEL_H
#define MW_SPLIT_CONTROLLER_MODEL_H
#include <stddef.h>
typedef enum { MWPaneSkipUnloaded, MWPaneHideLoaded, MWPaneShow } MWPaneVisibility;
/* Collapsed panes never require a view load. A loaded collapsed pane is
 * detached from the visible split; the item and its child remain owned. */
static inline MWPaneVisibility mw_split_item_visibility(int collapsed,int loaded) {
    return !collapsed?MWPaneShow:loaded?MWPaneHideLoaded:MWPaneSkipUnloaded;
}
static inline size_t mw_split_item_insert_slot(size_t requested,size_t remaining) {
    return requested<remaining?requested:remaining;
}
#endif
