package controllers

import (
	"context"
	"errors"
	"net/http"
	"strconv"
	"time"

	"chirper-beego/models"

	"github.com/beego/beego/v2/client/orm"
	"github.com/beego/beego/v2/core/logs"
	"github.com/beego/beego/v2/server/web"
)

const (
	pageSize     = 50
	queryTimeout = 3 * time.Second
)

type ChirpController struct {
	web.Controller
}

type chirpPage struct {
	Count    int64                  `json:"count"`
	Next     *string                `json:"next"`
	Previous *string                `json:"previous"`
	Results  []models.ChirpResponse `json:"results"`
}

type errorResponse struct {
	Detail string `json:"detail"`
}

func (c *ChirpController) List() {
	page, err := strconv.Atoi(c.GetString("page", "1"))
	maxInt := int(^uint(0) >> 1)
	if err != nil || page < 1 || page-1 > maxInt/pageSize {
		c.respond(http.StatusBadRequest, errorResponse{Detail: "Page must be a positive integer within range."})
		return
	}

	ctx, cancel := context.WithTimeout(c.Ctx.Request.Context(), queryTimeout)
	defer cancel()
	count, err := models.CountChirps(ctx)
	if err != nil {
		c.databaseError(err)
		return
	}
	lastPage := int64(1)
	if count > 0 {
		lastPage = (count-1)/pageSize + 1
	}
	if int64(page) > lastPage {
		c.respond(http.StatusNotFound, errorResponse{Detail: "Invalid page."})
		return
	}

	chirps, err := models.GetChirps(ctx, pageSize, (page-1)*pageSize)
	if err != nil {
		c.databaseError(err)
		return
	}

	response := chirpPage{
		Count: count, Results: make([]models.ChirpResponse, 0, len(chirps)),
	}
	for _, chirp := range chirps {
		response.Results = append(response.Results, models.NewChirpResponse(chirp))
	}
	if int64(page) < lastPage {
		response.Next = pageLink(page + 1)
	}
	if page > 1 {
		response.Previous = pageLink(page - 1)
	}
	c.respond(http.StatusOK, response)
}

func (c *ChirpController) Show() {
	id, err := strconv.ParseUint(c.Ctx.Input.Param(":id"), 10, 64)
	if err != nil || id == 0 {
		c.respond(http.StatusNotFound, errorResponse{Detail: "Not found."})
		return
	}

	ctx, cancel := context.WithTimeout(c.Ctx.Request.Context(), queryTimeout)
	defer cancel()

	chirp, err := models.GetChirp(ctx, id)
	if errors.Is(err, orm.ErrNoRows) {
		c.respond(http.StatusNotFound, errorResponse{Detail: "Not found."})
		return
	}
	if err != nil {
		c.databaseError(err)
		return
	}
	c.respond(http.StatusOK, models.NewChirpResponse(chirp))
}

func (c *ChirpController) respond(status int, body any) {
	c.Ctx.Output.SetStatus(status)
	c.Data["json"] = body
	if err := c.ServeJSON(); err != nil {
		logs.Error("write JSON response: %v", err)
	}
}

func (c *ChirpController) databaseError(err error) {
	if errors.Is(c.Ctx.Request.Context().Err(), context.Canceled) {
		return
	}
	if errors.Is(err, context.DeadlineExceeded) {
		c.respond(http.StatusGatewayTimeout, errorResponse{Detail: "Database request timed out."})
		return
	}
	logs.Error("database request failed: %v", err)
	c.respond(http.StatusInternalServerError, errorResponse{Detail: "Internal server error."})
}

func pageLink(page int) *string {
	link := "/api/v1/chirps?page=" + strconv.Itoa(page)
	return &link
}
