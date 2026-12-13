package models

import (
	"context"
	"time"

	"github.com/beego/beego/v2/client/orm"
)

func init() {
	orm.RegisterModel(new(Author), new(Chirp))
}

type Author struct {
	ID        uint64    `orm:"column(id);auto" json:"id"`
	Username  string    `orm:"size(255)" json:"username"`
	CreatedAt time.Time `orm:"auto_now_add;type(datetime)" json:"created_at"`
	UpdatedAt time.Time `orm:"auto_now;type(datetime)" json:"updated_at"`
}

func (*Author) TableName() string { return "authors" }

type Chirp struct {
	ID        uint64    `orm:"column(id);auto" json:"id"`
	Text      string    `orm:"size(255)" json:"text"`
	Author    *Author   `orm:"rel(fk)" json:"author"`
	CreatedAt time.Time `orm:"auto_now_add;type(datetime)" json:"created_at"`
	UpdatedAt time.Time `orm:"auto_now;type(datetime)" json:"updated_at"`
}

func (*Chirp) TableName() string { return "chirps" }

func CountChirps(ctx context.Context) (int64, error) {
	return orm.NewOrm().QueryTable(new(Chirp)).CountWithCtx(ctx)
}

func GetChirps(ctx context.Context, limit, offset int) ([]Chirp, error) {
	chirps := make([]Chirp, 0, limit)
	_, err := orm.NewOrm().QueryTable(new(Chirp)).
		RelatedSel("Author").OrderBy("-ID").
		Limit(limit, offset).AllWithCtx(ctx, &chirps)
	return chirps, err
}

func GetChirp(ctx context.Context, id uint64) (Chirp, error) {
	var chirp Chirp
	err := orm.NewOrm().QueryTable(new(Chirp)).
		Filter("ID", id).RelatedSel("Author").OneWithCtx(ctx, &chirp)
	return chirp, err
}

// Beego stores the foreign key through Author; expose it separately in JSON too.
type ChirpResponse struct {
	Chirp
	AuthorID uint64 `json:"author_id"`
}

func NewChirpResponse(chirp Chirp) ChirpResponse {
	return ChirpResponse{Chirp: chirp, AuthorID: chirp.Author.ID}
}
