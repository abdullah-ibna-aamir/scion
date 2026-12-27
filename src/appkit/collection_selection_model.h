#ifndef MW_COLLECTION_SELECTION_MODEL_H
#define MW_COLLECTION_SELECTION_MODEL_H
#include <stddef.h>
#include <stdint.h>
static inline int mw_collection_valid_index(int64_t section,int64_t item,size_t sections,size_t itemsInSection){
    return section>=0&&item>=0&&(uint64_t)section<sections&&(uint64_t)item<itemsInSection;
}
static inline int mw_collection_precedes(int64_t section,int64_t item,int64_t otherSection,int64_t otherItem){
    return section<otherSection||(section==otherSection&&item<otherItem);
}
/* If a required selection is being cleared, preserve a still-valid prior
 * selection. Otherwise use the first item in the current section model. */
typedef enum {MWCollectionEmpty,MWCollectionKeepPrior,MWCollectionChooseFirst} MWCollectionSelectionFallback;
static inline MWCollectionSelectionFallback mw_collection_selection_fallback(int selectable,int allowsEmpty,int hasPrior,int hasItems){
    return !selectable||allowsEmpty||!hasItems?MWCollectionEmpty:hasPrior?MWCollectionKeepPrior:MWCollectionChooseFirst;
}
#endif
