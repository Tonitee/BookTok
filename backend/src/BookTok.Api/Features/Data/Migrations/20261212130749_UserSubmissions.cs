using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace BookTok.Api.Features.Data.Migrations
{
    /// <inheritdoc />
    public partial class UserSubmissions : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<Guid>(
                name: "CreatedByUserId",
                table: "works",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "CreatedByUserId",
                table: "editions",
                type: "uuid",
                nullable: true);

            migrationBuilder.CreateIndex(
                name: "IX_works_CreatedByUserId",
                table: "works",
                column: "CreatedByUserId");

            migrationBuilder.CreateIndex(
                name: "IX_editions_CreatedByUserId",
                table: "editions",
                column: "CreatedByUserId");

            migrationBuilder.AddForeignKey(
                name: "FK_editions_users_CreatedByUserId",
                table: "editions",
                column: "CreatedByUserId",
                principalTable: "users",
                principalColumn: "Id",
                onDelete: ReferentialAction.SetNull);

            migrationBuilder.AddForeignKey(
                name: "FK_works_users_CreatedByUserId",
                table: "works",
                column: "CreatedByUserId",
                principalTable: "users",
                principalColumn: "Id",
                onDelete: ReferentialAction.SetNull);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropForeignKey(
                name: "FK_editions_users_CreatedByUserId",
                table: "editions");

            migrationBuilder.DropForeignKey(
                name: "FK_works_users_CreatedByUserId",
                table: "works");

            migrationBuilder.DropIndex(
                name: "IX_works_CreatedByUserId",
                table: "works");

            migrationBuilder.DropIndex(
                name: "IX_editions_CreatedByUserId",
                table: "editions");

            migrationBuilder.DropColumn(
                name: "CreatedByUserId",
                table: "works");

            migrationBuilder.DropColumn(
                name: "CreatedByUserId",
                table: "editions");
        }
    }
}
