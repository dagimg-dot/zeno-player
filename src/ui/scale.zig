//! The few sizes text comes in, and how round corners are. Every view takes
//! its numbers from here.

pub const text = struct {
    /// What stands beside something: a value, a note, a key.
    pub const small = 12;
    pub const body = 13;
    pub const title = 16;
};

/// A box inside another, so many points from its edge, is rounder by as many
/// less.
pub const round = struct {
    pub const small = 5;
    pub const control = 8;
    pub const card = 12;
    pub const large = 16;
};
